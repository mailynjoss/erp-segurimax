-- =====================================================================
-- MÓDULO FLOTA
-- =====================================================================

CREATE TABLE flota.tipo_vehiculo (
    tipo_vehiculo_id BIGSERIAL PRIMARY KEY,
    codigo           TEXT NOT NULL,
    nombre           TEXT NOT NULL,
    categoria        TEXT NOT NULL CONSTRAINT ck_tipo_vehiculo_categoria CHECK (categoria IN
                          ('moto','auto','camioneta','camion','bus','otro')),
    activo           BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_tipo_vehiculo_codigo UNIQUE (codigo)
);

CREATE TABLE flota.tipo_servicio (
    tipo_servicio_id BIGSERIAL PRIMARY KEY,
    codigo           TEXT NOT NULL,
    nombre           TEXT NOT NULL,
    categoria_vehiculo TEXT CONSTRAINT ck_tipo_servicio_categoria CHECK (categoria_vehiculo IN
                          ('moto','auto','camioneta','camion','bus','otro')),   -- NULL = aplica a todos
    activo           BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_tipo_servicio_codigo UNIQUE (codigo)
);

-- Integración con Traccar por organización (cada una tiene su servidor)
CREATE TABLE flota.integracion_traccar (
    integracion_id BIGSERIAL PRIMARY KEY,
    org_id         BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    base_url       TEXT NOT NULL,
    usuario        TEXT,
    -- cifrado reversible (pgp_sym_encrypt), no hash: el worker necesita el token original.
    -- La clave vive en el backend, nunca en la base.
    token_cifrado  BYTEA,
    activo         BOOLEAN NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_integracion_traccar_org UNIQUE (org_id)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON flota.integracion_traccar
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE flota.vehiculo (
    vehiculo_id        BIGSERIAL PRIMARY KEY,
    org_id             BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    tipo_vehiculo_id   BIGINT NOT NULL REFERENCES flota.tipo_vehiculo(tipo_vehiculo_id),
    placa              TEXT NOT NULL,
    numero_unidad      INT,
    color              TEXT,
    marca              TEXT,
    modelo             TEXT,
    anio               INT CONSTRAINT ck_vehiculo_anio CHECK (anio BETWEEN 1900 AND 2100),
    chasis             TEXT,
    motor              TEXT,
    cilindraje         INT CONSTRAINT ck_vehiculo_cilindraje CHECK (cilindraje > 0),
    km_actuales        INT NOT NULL DEFAULT 0 CONSTRAINT ck_vehiculo_km CHECK (km_actuales >= 0),  -- lo mantiene la base
    estado             TEXT NOT NULL DEFAULT 'operativo'
                            CONSTRAINT ck_vehiculo_estado CHECK (estado IN ('operativo','taller','baja')),
    traccar_device_id  TEXT,
    gps_imei           TEXT,
    gps_lat            NUMERIC(9,6) CONSTRAINT ck_vehiculo_lat CHECK (gps_lat BETWEEN -90 AND 90),
    gps_lon            NUMERIC(9,6) CONSTRAINT ck_vehiculo_lon CHECK (gps_lon BETWEEN -180 AND 180),
    ultima_posicion_at TIMESTAMPTZ,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at         TIMESTAMPTZ,
    CONSTRAINT ck_vehiculo_baja CHECK ((estado = 'baja') = (deleted_at IS NOT NULL))
);
CREATE INDEX ix_vehiculo_org ON flota.vehiculo(org_id);
CREATE UNIQUE INDEX uq_vehiculo_placa ON flota.vehiculo(org_id, placa) WHERE deleted_at IS NULL;
CREATE UNIQUE INDEX uq_vehiculo_traccar_device ON flota.vehiculo(org_id, traccar_device_id)
    WHERE traccar_device_id IS NOT NULL AND deleted_at IS NULL;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON flota.vehiculo
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- El kilometraje solo avanza, salvo cambio de odómetro, que se registra aparte.
CREATE OR REPLACE FUNCTION flota.trg_vehiculo_km()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.km_actuales < OLD.km_actuales AND current_setting('flota.cambio_odometro', true) IS DISTINCT FROM 'si' THEN
        RAISE EXCEPTION 'El kilometraje del vehículo % no puede bajar de % a %', OLD.placa, OLD.km_actuales, NEW.km_actuales;
    END IF;
    IF OLD.deleted_at IS NOT NULL AND NEW.deleted_at IS NOT NULL AND to_jsonb(NEW) - 'updated_at' <> to_jsonb(OLD) - 'updated_at' THEN
        RAISE EXCEPTION 'El vehículo % está dado de baja y no admite cambios', OLD.placa;
    END IF;
    IF NEW.deleted_at IS NOT NULL AND OLD.deleted_at IS NULL THEN
        IF EXISTS (SELECT 1 FROM flota.asignacion_vehiculo WHERE vehiculo_id = OLD.vehiculo_id AND fecha_fin IS NULL) THEN
            RAISE EXCEPTION 'El vehículo % tiene una asignación vigente; ciérrala antes de darlo de baja', OLD.placa;
        END IF;
        IF EXISTS (SELECT 1 FROM inventario.orden_trabajo WHERE vehiculo_id = OLD.vehiculo_id AND estado IN ('abierta','en_proceso')) THEN
            RAISE EXCEPTION 'El vehículo % tiene una orden de trabajo abierta', OLD.placa;
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER vehiculo_km BEFORE UPDATE ON flota.vehiculo FOR EACH ROW EXECUTE FUNCTION flota.trg_vehiculo_km();

-- Comprobación reutilizable: el vehículo y el conductor de un registro deben estar operativos.
CREATE OR REPLACE FUNCTION flota.exigir_activos(p_vehiculo bigint, p_conductor bigint, p_exigir_licencia boolean DEFAULT false)
RETURNS void LANGUAGE plpgsql STABLE AS $$
DECLARE v record;
BEGIN
    IF p_vehiculo IS NOT NULL THEN
        SELECT placa, deleted_at INTO v FROM flota.vehiculo WHERE vehiculo_id = p_vehiculo;
        IF v.deleted_at IS NOT NULL THEN RAISE EXCEPTION 'El vehículo % está dado de baja', v.placa; END IF;
    END IF;
    IF p_conductor IS NOT NULL THEN
        SELECT nombre, activo, licencia_vencimiento INTO v FROM flota.conductor WHERE conductor_id = p_conductor;
        IF NOT v.activo THEN RAISE EXCEPTION 'El conductor % está inactivo', v.nombre; END IF;
        IF p_exigir_licencia AND (v.licencia_vencimiento IS NULL OR v.licencia_vencimiento < current_date) THEN
            RAISE EXCEPTION 'El conductor % tiene la licencia vencida o sin registrar', v.nombre;
        END IF;
    END IF;
END;
$$;

-- Documentos del vehículo: matrícula, revisión técnica, SOAT...
-- 'vencido' no se guarda: se calcula en la vista v_documento_estado.
CREATE TABLE flota.tipo_documento (
    tipo_documento_id BIGSERIAL PRIMARY KEY,
    codigo   TEXT NOT NULL,
    nombre   TEXT NOT NULL,
    aplica_a TEXT NOT NULL CONSTRAINT ck_tipo_documento_aplica CHECK (aplica_a IN ('vehiculo','conductor')),
    activo   BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_tipo_documento_codigo UNIQUE (codigo)
);

CREATE TABLE flota.vehiculo_documento (
    doc_id            BIGSERIAL PRIMARY KEY,
    vehiculo_id       BIGINT NOT NULL REFERENCES flota.vehiculo(vehiculo_id) ON DELETE CASCADE,
    tipo_documento_id BIGINT NOT NULL REFERENCES flota.tipo_documento(tipo_documento_id),
    numero            TEXT,
    emitido_en        DATE,
    vencimiento       DATE,
    en_tramite        BOOLEAN NOT NULL DEFAULT FALSE,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_veh_doc_fechas CHECK (emitido_en IS NULL OR vencimiento IS NULL OR vencimiento >= emitido_en)
);
CREATE INDEX ix_veh_doc_venc ON flota.vehiculo_documento(vencimiento);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON flota.vehiculo_documento
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();
-- El escaneo va en comun.archivo con entidad = 'vehiculo_documento'.

CREATE TABLE flota.conductor (
    conductor_id         BIGSERIAL PRIMARY KEY,
    org_id               BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    empleado_id          BIGINT,
    cedula               TEXT NOT NULL CONSTRAINT ck_conductor_cedula CHECK (cedula ~ '^[0-9]{10}$'),
    nombre               TEXT NOT NULL,
    telefono             TEXT,
    licencia_tipo        TEXT,
    licencia_numero      TEXT,
    licencia_vencimiento DATE,
    activo               BOOLEAN NOT NULL DEFAULT TRUE,
    created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_conductor_cedula UNIQUE (org_id, cedula)
);
CREATE INDEX ix_conductor_lic_venc ON flota.conductor(licencia_vencimiento);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON flota.conductor
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE flota.conductor_documento (
    doc_id            BIGSERIAL PRIMARY KEY,
    conductor_id      BIGINT NOT NULL REFERENCES flota.conductor(conductor_id) ON DELETE CASCADE,
    tipo_documento_id BIGINT NOT NULL REFERENCES flota.tipo_documento(tipo_documento_id),
    numero            TEXT,
    emitido_en        DATE,
    vencimiento       DATE,
    en_tramite        BOOLEAN NOT NULL DEFAULT FALSE,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_cond_doc_fechas CHECK (emitido_en IS NULL OR vencimiento IS NULL OR vencimiento >= emitido_en)
);
CREATE INDEX ix_cond_doc_venc ON flota.conductor_documento(vencimiento);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON flota.conductor_documento
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- El tipo de documento debe ser del ámbito correcto
CREATE OR REPLACE FUNCTION flota.trg_documento_ambito()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_aplica text;
BEGIN
    SELECT aplica_a INTO v_aplica FROM flota.tipo_documento WHERE tipo_documento_id = NEW.tipo_documento_id;
    IF v_aplica <> TG_ARGV[0] THEN RAISE EXCEPTION 'Ese tipo de documento es de %, no de %', v_aplica, TG_ARGV[0]; END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER documento_ambito BEFORE INSERT OR UPDATE ON flota.vehiculo_documento
    FOR EACH ROW EXECUTE FUNCTION flota.trg_documento_ambito('vehiculo');
CREATE TRIGGER documento_ambito BEFORE INSERT OR UPDATE ON flota.conductor_documento
    FOR EACH ROW EXECUTE FUNCTION flota.trg_documento_ambito('conductor');

CREATE VIEW flota.v_documento_estado WITH (security_invoker = true) AS
SELECT 'vehiculo' AS ambito, v.org_id, d.doc_id, d.vehiculo_id AS titular_id, v.placa AS titular, t.nombre AS documento,
       d.numero, d.vencimiento, d.en_tramite,
       CASE WHEN d.en_tramite THEN 'en_tramite' WHEN d.vencimiento IS NULL THEN 'sin_vencimiento'
            WHEN d.vencimiento < current_date THEN 'vencido'
            WHEN d.vencimiento < current_date + 30 THEN 'por_vencer' ELSE 'vigente' END AS estado
FROM flota.vehiculo_documento d JOIN flota.vehiculo v USING (vehiculo_id) JOIN flota.tipo_documento t USING (tipo_documento_id)
WHERE v.deleted_at IS NULL
UNION ALL
SELECT 'conductor', c.org_id, d.doc_id, d.conductor_id, c.nombre, t.nombre, d.numero, d.vencimiento, d.en_tramite,
       CASE WHEN d.en_tramite THEN 'en_tramite' WHEN d.vencimiento IS NULL THEN 'sin_vencimiento'
            WHEN d.vencimiento < current_date THEN 'vencido'
            WHEN d.vencimiento < current_date + 30 THEN 'por_vencer' ELSE 'vigente' END
FROM flota.conductor_documento d JOIN flota.conductor c USING (conductor_id) JOIN flota.tipo_documento t USING (tipo_documento_id)
WHERE c.activo;

CREATE TABLE flota.capacitacion (
    cap_id             BIGSERIAL PRIMARY KEY,
    org_id             BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    cliente_agencia_id BIGINT REFERENCES clientes.cliente_agencia(cliente_agencia_id),
    tipo               TEXT NOT NULL,
    nombre             TEXT NOT NULL,
    fecha              DATE NOT NULL,
    lugar              TEXT,
    instructor         TEXT,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_cap_fecha ON flota.capacitacion(fecha DESC);

CREATE TABLE flota.capacitacion_asistente (
    asistente_id  BIGSERIAL PRIMARY KEY,
    cap_id        BIGINT NOT NULL REFERENCES flota.capacitacion(cap_id) ON DELETE CASCADE,
    conductor_id  BIGINT REFERENCES flota.conductor(conductor_id),
    nombre        TEXT NOT NULL,
    cedula        TEXT,
    puntaje       NUMERIC(5,2) CONSTRAINT ck_cap_asistente_puntaje CHECK (puntaje BETWEEN 0 AND 100),
    aprobado      BOOLEAN,
    vencimiento   DATE,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_cap_asis_cap ON flota.capacitacion_asistente(cap_id);
-- El certificado escaneado va en comun.archivo con entidad = 'capacitacion_asistente'.

-- Asignación: qué vehículo sirve a qué agencia y con qué conductor.
CREATE TABLE flota.asignacion_vehiculo (
    asignacion_id      BIGSERIAL PRIMARY KEY,
    org_id             BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    vehiculo_id        BIGINT NOT NULL REFERENCES flota.vehiculo(vehiculo_id),
    cliente_agencia_id BIGINT REFERENCES clientes.cliente_agencia(cliente_agencia_id),
    conductor_id       BIGINT REFERENCES flota.conductor(conductor_id),
    fecha_inicio       DATE NOT NULL,
    fecha_fin          DATE,
    motivo_cambio      TEXT,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_asignacion_fechas CHECK (fecha_fin IS NULL OR fecha_fin >= fecha_inicio),
    -- un vehículo no puede estar en dos asignaciones que se crucen en el tiempo
    CONSTRAINT ex_asignacion_vehiculo_solape EXCLUDE USING gist
        (vehiculo_id WITH =, daterange(fecha_inicio, fecha_fin, '[]') WITH &&),
    -- ni un conductor en dos vehículos a la vez
    CONSTRAINT ex_asignacion_conductor_solape EXCLUDE USING gist
        (conductor_id WITH =, daterange(fecha_inicio, fecha_fin, '[]') WITH &&) WHERE (conductor_id IS NOT NULL)
);
CREATE INDEX ix_asig_veh ON flota.asignacion_vehiculo(vehiculo_id, fecha_inicio DESC);

CREATE OR REPLACE FUNCTION flota.trg_asignacion_activos()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    PERFORM flota.exigir_activos(NEW.vehiculo_id, NEW.conductor_id, true);
    RETURN NEW;
END;
$$;
CREATE TRIGGER asignacion_activos BEFORE INSERT ON flota.asignacion_vehiculo
    FOR EACH ROW EXECUTE FUNCTION flota.trg_asignacion_activos();

CREATE TABLE flota.geocerca (
    geocerca_id         BIGSERIAL PRIMARY KEY,
    org_id              BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    traccar_geofence_id TEXT,
    nombre              TEXT NOT NULL,
    tipo_geocerca       TEXT NOT NULL CONSTRAINT ck_geocerca_tipo CHECK (tipo_geocerca IN ('circular','poligono')),
    centro_lat          NUMERIC(9,6) CONSTRAINT ck_geocerca_lat CHECK (centro_lat BETWEEN -90 AND 90),
    centro_lon          NUMERIC(9,6) CONSTRAINT ck_geocerca_lon CHECK (centro_lon BETWEEN -180 AND 180),
    radio               NUMERIC(10,2) CONSTRAINT ck_geocerca_radio CHECK (radio > 0),
    poligono            JSONB,
    activo              BOOLEAN NOT NULL DEFAULT TRUE,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_geocerca_forma CHECK (
        (tipo_geocerca = 'circular' AND centro_lat IS NOT NULL AND centro_lon IS NOT NULL AND radio IS NOT NULL) OR
        (tipo_geocerca = 'poligono' AND poligono IS NOT NULL))
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON flota.geocerca
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();
CREATE UNIQUE INDEX uq_geocerca_traccar ON flota.geocerca(org_id, traccar_geofence_id) WHERE traccar_geofence_id IS NOT NULL;

-- Eventos de Traccar. vehiculo_id puede ser NULL: un GPS que aún no se enlazó
-- no pierde sus alertas; el worker guarda el device y se enlaza después.
CREATE TABLE flota.alerta_rastreo (
    alerta_id         BIGSERIAL PRIMARY KEY,
    org_id            BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    vehiculo_id       BIGINT REFERENCES flota.vehiculo(vehiculo_id),
    traccar_device_id TEXT NOT NULL,
    geocerca_id       BIGINT REFERENCES flota.geocerca(geocerca_id),
    traccar_event_id  TEXT,
    tipo              TEXT NOT NULL CONSTRAINT ck_alerta_tipo CHECK (tipo IN
                            ('geocerca_in','geocerca_out','velocidad','encendido','apagado','sos','otro')),
    severidad         TEXT NOT NULL DEFAULT 'media'
                           CONSTRAINT ck_alerta_severidad CHECK (severidad IN ('baja','media','alta','critica')),
    lat               NUMERIC(9,6) CONSTRAINT ck_alerta_lat CHECK (lat BETWEEN -90 AND 90),
    lon               NUMERIC(9,6) CONSTRAINT ck_alerta_lon CHECK (lon BETWEEN -180 AND 180),
    velocidad_kmh     NUMERIC(6,2) CONSTRAINT ck_alerta_velocidad CHECK (velocidad_kmh >= 0),
    ocurrido_en       TIMESTAMPTZ NOT NULL,
    procesada         BOOLEAN NOT NULL DEFAULT FALSE,
    atendida_por      BIGINT REFERENCES registry.usuario(usuario_id),
    atendida_en       TIMESTAMPTZ,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_alerta_veh_fecha ON flota.alerta_rastreo(vehiculo_id, ocurrido_en DESC);
CREATE INDEX ix_alerta_org_proc  ON flota.alerta_rastreo(org_id, procesada) WHERE NOT procesada;
CREATE INDEX ix_alerta_sin_vehiculo ON flota.alerta_rastreo(org_id, traccar_device_id) WHERE vehiculo_id IS NULL;
-- INSERT ... ON CONFLICT (org_id, traccar_event_id) WHERE traccar_event_id IS NOT NULL DO NOTHING
CREATE UNIQUE INDEX uq_alerta_traccar_event ON flota.alerta_rastreo(org_id, traccar_event_id) WHERE traccar_event_id IS NOT NULL;

CREATE TABLE flota.viaje (
    viaje_id           BIGSERIAL PRIMARY KEY,
    org_id             BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    vehiculo_id        BIGINT NOT NULL REFERENCES flota.vehiculo(vehiculo_id),
    conductor_id       BIGINT REFERENCES flota.conductor(conductor_id),
    cliente_agencia_id BIGINT REFERENCES clientes.cliente_agencia(cliente_agencia_id),
    km_inicio          INT CONSTRAINT ck_viaje_km_inicio CHECK (km_inicio >= 0),
    km_fin             INT CONSTRAINT ck_viaje_km_fin CHECK (km_fin >= km_inicio),
    origen             TEXT,
    destino            TEXT,
    ruta_geojson       JSONB,
    inicio_at          TIMESTAMPTZ NOT NULL,
    fin_at             TIMESTAMPTZ CONSTRAINT ck_viaje_fechas CHECK (fin_at >= inicio_at),
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_viaje_veh ON flota.viaje(vehiculo_id, inicio_at DESC);
CREATE UNIQUE INDEX uq_viaje_abierto ON flota.viaje(vehiculo_id) WHERE fin_at IS NULL;

CREATE OR REPLACE FUNCTION flota.trg_viaje()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_km int;
BEGIN
    IF TG_OP = 'INSERT' THEN
        PERFORM flota.exigir_activos(NEW.vehiculo_id, NEW.conductor_id, true);
        SELECT km_actuales INTO v_km FROM flota.vehiculo WHERE vehiculo_id = NEW.vehiculo_id;
        IF NEW.km_inicio IS NOT NULL AND NEW.km_inicio < v_km THEN
            RAISE EXCEPTION 'El kilometraje inicial % es menor que el último del vehículo (%)', NEW.km_inicio, v_km;
        END IF;
    END IF;
    IF NEW.km_fin IS NOT NULL AND NEW.fin_at IS NOT NULL AND (TG_OP = 'INSERT' OR OLD.km_fin IS DISTINCT FROM NEW.km_fin) THEN
        UPDATE flota.vehiculo SET km_actuales = greatest(km_actuales, NEW.km_fin) WHERE vehiculo_id = NEW.vehiculo_id;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER viaje_ciclo BEFORE INSERT OR UPDATE ON flota.viaje FOR EACH ROW EXECUTE FUNCTION flota.trg_viaje();

CREATE TABLE flota.llenado_combustible (
    llenado_id         BIGSERIAL PRIMARY KEY,
    org_id             BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    vehiculo_id        BIGINT NOT NULL REFERENCES flota.vehiculo(vehiculo_id),
    conductor_id       BIGINT REFERENCES flota.conductor(conductor_id),
    km_actual          INT NOT NULL CONSTRAINT ck_llenado_km CHECK (km_actual >= 0),
    km_anterior        INT,                       -- lo pone la base: último llenado del vehículo
    galones            NUMERIC(8,3) NOT NULL CONSTRAINT ck_llenado_galones CHECK (galones > 0),   -- en Ecuador se despacha en galones
    costo_total        NUMERIC(12,2) NOT NULL CONSTRAINT ck_llenado_costo CHECK (costo_total >= 0),
    rendimiento_km_gal NUMERIC(8,2) GENERATED ALWAYS AS
                           (CASE WHEN km_anterior IS NOT NULL AND km_actual > km_anterior THEN round((km_actual - km_anterior) / galones, 2) END) STORED,
    estacion           TEXT,
    fecha              TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_llenado_veh_fecha ON flota.llenado_combustible(vehiculo_id, fecha DESC);

CREATE OR REPLACE FUNCTION flota.trg_llenado()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_km int;
BEGIN
    PERFORM flota.exigir_activos(NEW.vehiculo_id, NEW.conductor_id);
    SELECT km_actuales INTO v_km FROM flota.vehiculo WHERE vehiculo_id = NEW.vehiculo_id;
    IF NEW.km_actual < v_km THEN
        RAISE EXCEPTION 'El kilometraje % es menor que el último registrado del vehículo (%)', NEW.km_actual, v_km;
    END IF;
    SELECT km_actual INTO NEW.km_anterior FROM flota.llenado_combustible
     WHERE vehiculo_id = NEW.vehiculo_id ORDER BY fecha DESC, llenado_id DESC LIMIT 1;
    UPDATE flota.vehiculo SET km_actuales = NEW.km_actual WHERE vehiculo_id = NEW.vehiculo_id;
    RETURN NEW;
END;
$$;
CREATE TRIGGER llenado_km BEFORE INSERT ON flota.llenado_combustible FOR EACH ROW EXECUTE FUNCTION flota.trg_llenado();

CREATE TABLE flota.regla_mantenimiento (
    regla_id         BIGSERIAL PRIMARY KEY,
    org_id           BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    tipo_servicio_id BIGINT NOT NULL REFERENCES flota.tipo_servicio(tipo_servicio_id),
    tipo_vehiculo_id BIGINT REFERENCES flota.tipo_vehiculo(tipo_vehiculo_id),   -- NULL = toda la flota
    intervalo_km     INT CONSTRAINT ck_regla_km CHECK (intervalo_km > 0),
    intervalo_dias   INT CONSTRAINT ck_regla_dias CHECK (intervalo_dias > 0),
    activo           BOOLEAN NOT NULL DEFAULT TRUE,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_regla_intervalo CHECK (intervalo_km IS NOT NULL OR intervalo_dias IS NOT NULL),
    CONSTRAINT uq_regla_mant UNIQUE NULLS NOT DISTINCT (org_id, tipo_servicio_id, tipo_vehiculo_id)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON flota.regla_mantenimiento
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE flota.mantenimiento_ejecutado (
    mant_id       BIGSERIAL PRIMARY KEY,
    org_id        BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    vehiculo_id   BIGINT NOT NULL REFERENCES flota.vehiculo(vehiculo_id),
    regla_id      BIGINT REFERENCES flota.regla_mantenimiento(regla_id),
    orden_id      BIGINT REFERENCES inventario.orden_trabajo(orden_id),
    km_ejecucion  INT NOT NULL CONSTRAINT ck_mant_km CHECK (km_ejecucion >= 0),
    fecha         DATE NOT NULL DEFAULT CURRENT_DATE,
    proximo_km    INT,    -- los calcula la base desde la regla
    proxima_fecha DATE,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_mant_veh_fecha ON flota.mantenimiento_ejecutado(vehiculo_id, fecha DESC);
CREATE UNIQUE INDEX uq_mant_orden_regla ON flota.mantenimiento_ejecutado(orden_id, regla_id) WHERE orden_id IS NOT NULL AND regla_id IS NOT NULL;

CREATE OR REPLACE FUNCTION flota.trg_mantenimiento()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE r record;
BEGIN
    PERFORM flota.exigir_activos(NEW.vehiculo_id, NULL);
    IF NEW.regla_id IS NOT NULL THEN
        SELECT intervalo_km, intervalo_dias INTO r FROM flota.regla_mantenimiento WHERE regla_id = NEW.regla_id;
        NEW.proximo_km    := CASE WHEN r.intervalo_km   IS NOT NULL THEN NEW.km_ejecucion + r.intervalo_km END;
        NEW.proxima_fecha := CASE WHEN r.intervalo_dias IS NOT NULL THEN NEW.fecha + r.intervalo_dias END;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER mantenimiento_proximo BEFORE INSERT ON flota.mantenimiento_ejecutado FOR EACH ROW EXECUTE FUNCTION flota.trg_mantenimiento();

-- Al cerrar una orden queda registrado el mantenimiento que cumplió.
CREATE OR REPLACE FUNCTION flota.trg_ot_registra_mantenimiento()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_regla bigint; v_tipo_veh bigint;
BEGIN
    SELECT tipo_vehiculo_id INTO v_tipo_veh FROM flota.vehiculo WHERE vehiculo_id = NEW.vehiculo_id;
    SELECT regla_id INTO v_regla FROM flota.regla_mantenimiento
     WHERE org_id = NEW.org_id AND tipo_servicio_id = NEW.tipo_servicio_id AND activo
       AND (tipo_vehiculo_id = v_tipo_veh OR tipo_vehiculo_id IS NULL)
     ORDER BY tipo_vehiculo_id NULLS LAST LIMIT 1;   -- la específica pisa a la general
    INSERT INTO flota.mantenimiento_ejecutado(org_id, vehiculo_id, regla_id, orden_id, km_ejecucion, fecha)
    VALUES (NEW.org_id, NEW.vehiculo_id, v_regla, NEW.orden_id, NEW.km_cierre, NEW.fecha_cierre::date);
    RETURN NULL;
END;
$$;
CREATE TRIGGER ot_registra_mantenimiento AFTER UPDATE OF estado ON inventario.orden_trabajo
    FOR EACH ROW WHEN (NEW.estado = 'cerrada' AND OLD.estado <> 'cerrada')
    EXECUTE FUNCTION flota.trg_ot_registra_mantenimiento();

-- Qué mantenimiento le toca a cada vehículo, y si ya se pasó.
CREATE VIEW flota.v_mantenimiento_pendiente WITH (security_invoker = true) AS
WITH reglas AS (
    SELECT v.org_id, v.vehiculo_id, v.placa, v.km_actuales, r.regla_id, r.tipo_servicio_id, ts.nombre AS servicio, r.intervalo_km, r.intervalo_dias,
           row_number() OVER (PARTITION BY v.vehiculo_id, r.tipo_servicio_id ORDER BY r.tipo_vehiculo_id NULLS LAST) AS prioridad
    FROM flota.vehiculo v
    JOIN flota.regla_mantenimiento r ON r.org_id = v.org_id AND r.activo AND (r.tipo_vehiculo_id = v.tipo_vehiculo_id OR r.tipo_vehiculo_id IS NULL)
    JOIN flota.tipo_servicio ts ON ts.tipo_servicio_id = r.tipo_servicio_id
    WHERE v.deleted_at IS NULL
), ultimo AS (
    SELECT DISTINCT ON (vehiculo_id, regla_id) vehiculo_id, regla_id, km_ejecucion, fecha, proximo_km, proxima_fecha
    FROM flota.mantenimiento_ejecutado ORDER BY vehiculo_id, regla_id, fecha DESC, mant_id DESC
)
SELECT r.org_id, r.vehiculo_id, r.placa, r.servicio, r.regla_id, u.fecha AS ultimo_en, u.km_ejecucion AS ultimo_km,
       u.proximo_km, u.proxima_fecha, r.km_actuales,
       CASE WHEN u.regla_id IS NULL THEN 'sin_registro'
            WHEN (u.proximo_km IS NOT NULL AND r.km_actuales >= u.proximo_km) OR (u.proxima_fecha IS NOT NULL AND current_date >= u.proxima_fecha) THEN 'vencido'
            WHEN (u.proximo_km IS NOT NULL AND r.km_actuales >= u.proximo_km - 500) OR (u.proxima_fecha IS NOT NULL AND current_date >= u.proxima_fecha - 15) THEN 'proximo'
            ELSE 'al_dia' END AS estado
FROM reglas r LEFT JOIN ultimo u ON u.vehiculo_id = r.vehiculo_id AND u.regla_id = r.regla_id
WHERE r.prioridad = 1;


-- Historial de lecturas de odómetro por vehículo (RF-14).
-- El GPS manda salvo retroceso o salto; esos se marcan como incoherentes y no
-- actualizan vehiculo.km_actuales.
CREATE TABLE flota.odometro (
    odometro_id   BIGSERIAL PRIMARY KEY,
    org_id        BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    vehiculo_id   BIGINT NOT NULL REFERENCES flota.vehiculo(vehiculo_id),
    fecha         DATE NOT NULL,
    km            INT NOT NULL CONSTRAINT ck_odometro_km CHECK (km >= 0),
    fuente        TEXT NOT NULL CONSTRAINT ck_odometro_fuente CHECK (fuente IN ('gps','orden','manual')),
    reportado_por BIGINT REFERENCES registry.usuario(usuario_id),
    foto_url      TEXT,
    verificado    BOOLEAN NOT NULL DEFAULT FALSE,
    -- TRUE cuando el km retrocede o da un salto inverosímil respecto al último GPS;
    -- estos registros se conservan para auditoría pero no actualizan km_actuales.
    incoherente   BOOLEAN NOT NULL DEFAULT FALSE,
    nota          TEXT,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_odometro UNIQUE (vehiculo_id, fecha, fuente)
);
CREATE INDEX ix_odometro_vehiculo_fecha ON flota.odometro(vehiculo_id, fecha DESC);

-- Trigger: si la lectura no es incoherente y supera el km_actuales del vehículo,
-- lo actualiza; si lo supera el GPS pero bajó respecto a la lectura anterior GPS,
-- la marca como incoherente automáticamente.
CREATE OR REPLACE FUNCTION flota.trg_odometro_km()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_km_actual INT; v_km_ant_gps INT;
BEGIN
    SELECT km_actuales INTO v_km_actual FROM flota.vehiculo WHERE vehiculo_id = NEW.vehiculo_id;
    IF NEW.fuente = 'gps' AND NOT NEW.incoherente THEN
        SELECT km INTO v_km_ant_gps
        FROM flota.odometro
        WHERE vehiculo_id = NEW.vehiculo_id AND fuente = 'gps' AND NOT incoherente
        ORDER BY fecha DESC, odometro_id DESC LIMIT 1;
        IF v_km_ant_gps IS NOT NULL AND NEW.km < v_km_ant_gps THEN
            NEW.incoherente := TRUE;
            NEW.nota := COALESCE(NEW.nota || ' | ', '') || 'Retroceso detectado: anterior GPS=' || v_km_ant_gps;
        END IF;
    END IF;
    IF NOT NEW.incoherente AND NEW.km > v_km_actual THEN
        -- Permite retroceder solo con la variable de sesión (cambio de tablero)
        UPDATE flota.vehiculo SET km_actuales = NEW.km WHERE vehiculo_id = NEW.vehiculo_id;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER odometro_km BEFORE INSERT ON flota.odometro
    FOR EACH ROW EXECUTE FUNCTION flota.trg_odometro_km();

-- Novedades de conductores o unidades (RF-18/19/20).
-- Origen: acta del proveedor, WhatsApp, orden de trabajo o registro manual.
-- Se cierra indicando la orden que resuelve el problema.
CREATE TABLE flota.novedad (
    novedad_id       BIGSERIAL PRIMARY KEY,
    org_id           BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    vehiculo_id      BIGINT REFERENCES flota.vehiculo(vehiculo_id),
    conductor_id     BIGINT REFERENCES flota.conductor(conductor_id),
    fecha            DATE NOT NULL DEFAULT CURRENT_DATE,
    descripcion      TEXT NOT NULL,
    urgencia         TEXT NOT NULL DEFAULT 'normal'
                          CONSTRAINT ck_novedad_urgencia CHECK (urgencia IN ('baja','normal','alta','critica')),
    repuesto_sug_id  BIGINT REFERENCES inventario.producto(producto_id),   -- repuesto sugerido para resolverla
    origen           TEXT CONSTRAINT ck_novedad_origen CHECK (origen IN ('acta','whatsapp','orden','manual')),
    estado           TEXT NOT NULL DEFAULT 'abierta'
                          CONSTRAINT ck_novedad_estado CHECK (estado IN ('abierta','cerrada')),
    orden_cierre_id  BIGINT REFERENCES inventario.orden_trabajo(orden_id),
    cerrado_por      BIGINT REFERENCES registry.usuario(usuario_id),
    cerrado_en       TIMESTAMPTZ,
    created_by       BIGINT REFERENCES registry.usuario(usuario_id),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_novedad_cierre CHECK (
        (estado = 'cerrada') = (cerrado_en IS NOT NULL)),
    CONSTRAINT ck_novedad_sujeto CHECK (vehiculo_id IS NOT NULL OR conductor_id IS NOT NULL)
);
CREATE INDEX ix_novedad_org_estado ON flota.novedad(org_id, estado) WHERE estado = 'abierta';
CREATE TRIGGER set_updated_at BEFORE UPDATE ON flota.novedad
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Aceite que usa cada modelo de moto (XTZ 125 -> Ipone Katana, Pasola XC115B -> Motul Scooter).
-- Se empareja con flota.vehiculo.modelo sin distinguir mayúsculas. tipo_vehiculo no sirve para
-- esto: es la categoría (moto, auto, ...) y no distingue modelos.
CREATE TABLE flota.modelo_lubricante (
    modelo_lubricante_id BIGSERIAL PRIMARY KEY,
    org_id      BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    modelo      CITEXT NOT NULL,
    producto_id BIGINT NOT NULL REFERENCES inventario.producto(producto_id),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_modelo_lubricante UNIQUE (org_id, modelo)
);

-- Estado del aceite por vehículo: km y días restantes, texto corto (RF-15/16).
-- Lee ciclo_km, ciclo_dias y aviso_pct desde comun.parametro.
CREATE VIEW flota.v_estado_aceite WITH (security_invoker = true) AS
WITH params AS (
    SELECT
        MAX(CASE WHEN clave = 'ciclo_km'   THEN valor::int     END) AS ciclo_km,
        MAX(CASE WHEN clave = 'ciclo_dias' THEN valor::int     END) AS ciclo_dias,
        MAX(CASE WHEN clave = 'aviso_pct'  THEN valor::numeric END) AS aviso_pct
    FROM comun.parametro WHERE clave IN ('ciclo_km','ciclo_dias','aviso_pct')
),
ultimo_cambio AS (
    SELECT DISTINCT ON (me.vehiculo_id)
        me.vehiculo_id, me.km_ejecucion, me.fecha
    FROM flota.mantenimiento_ejecutado me
    JOIN flota.regla_mantenimiento rm USING (regla_id)
    JOIN flota.tipo_servicio ts USING (tipo_servicio_id)
    WHERE ts.nombre ILIKE '%aceite%'
    ORDER BY me.vehiculo_id, me.fecha DESC, me.mant_id DESC
)
SELECT
    v.vehiculo_id, v.placa, v.modelo, v.org_id, v.km_actuales,
    uc.km_ejecucion        AS km_ultimo_cambio,
    uc.fecha               AS fecha_ultimo_cambio,
    (v.km_actuales - uc.km_ejecucion)               AS km_recorridos,
    (CURRENT_DATE - uc.fecha)                        AS dias_transcurridos,
    (p.ciclo_km   - (v.km_actuales - uc.km_ejecucion))::int AS km_restantes,
    (p.ciclo_dias - (CURRENT_DATE  - uc.fecha))::int        AS dias_restantes,
    CASE
        WHEN uc.vehiculo_id IS NULL THEN 'sin_registro'
        WHEN (v.km_actuales - uc.km_ejecucion) >= p.ciclo_km
          OR (CURRENT_DATE  - uc.fecha)         >= p.ciclo_dias THEN 'vencido'
        WHEN (v.km_actuales - uc.km_ejecucion) >= p.ciclo_km   * p.aviso_pct
          OR (CURRENT_DATE  - uc.fecha)         >= p.ciclo_dias * p.aviso_pct THEN 'preventivo'
        ELSE 'al_dia'
    END AS estado,
    'el aceite se cambió hace ' || (CURRENT_DATE - uc.fecha)::text ||
    ' días y lleva ' || (v.km_actuales - uc.km_ejecucion)::text ||
    ' km recorridos' AS texto_corto
FROM flota.vehiculo v
CROSS JOIN params p
LEFT JOIN ultimo_cambio uc ON uc.vehiculo_id = v.vehiculo_id
WHERE v.deleted_at IS NULL;

-- Tendencia de desgaste de llantas por vehículo (RF-17).
-- Compara pares consecutivos de mediciones para calcular mm por km.
CREATE VIEW flota.v_tendencia_llantas WITH (security_invoker = true) AS
WITH med AS (
    SELECT ot.vehiculo_id, ot.org_id,
           date_trunc('day', ot.fecha_cierre)::date AS fecha,
           ot.km_cierre  AS km,
           ot.mm_llanta_del, ot.mm_llanta_tra
    FROM inventario.orden_trabajo ot
    WHERE ot.estado = 'cerrada'
      AND (ot.mm_llanta_del IS NOT NULL OR ot.mm_llanta_tra IS NOT NULL)
      AND ot.km_cierre IS NOT NULL
),
pares AS (
    SELECT vehiculo_id, org_id, fecha, km, mm_llanta_del, mm_llanta_tra,
           LAG(mm_llanta_del) OVER (PARTITION BY vehiculo_id ORDER BY fecha) AS mm_del_ant,
           LAG(mm_llanta_tra) OVER (PARTITION BY vehiculo_id ORDER BY fecha) AS mm_tra_ant,
           LAG(km)            OVER (PARTITION BY vehiculo_id ORDER BY fecha) AS km_ant
    FROM med
)
SELECT vehiculo_id, org_id, fecha, km, mm_llanta_del, mm_llanta_tra,
       ROUND((mm_del_ant - mm_llanta_del) / NULLIF(km - km_ant, 0), 4) AS desgaste_del_mm_km,
       ROUND((mm_tra_ant - mm_llanta_tra) / NULLIF(km - km_ant, 0), 4) AS desgaste_tra_mm_km
FROM pares
WHERE km_ant IS NOT NULL;

-- =====================================================================

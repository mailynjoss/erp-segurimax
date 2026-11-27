-- =====================================================================
-- SERLOGIN ERP — Base de datos del NEGOCIO
-- Base: serlogin_erp · Motor: PostgreSQL 15+ (UNIQUE NULLS NOT DISTINCT, btree_gist)
-- Versión: 3.3
-- Se carga junto con db/rls.sql (Row Level Security), que va después.
-- La identidad (organizaciones, usuarios, roles, OAuth) vive en OTRA base,
-- serlogin_central (db/central/), compartida por varios sistemas.
-- =====================================================================
-- Cambios 3.2 -> 3.3 (flota, decisiones del 24/11/2026):
--   * vehiculo.estado suma 'no_operativa'. Placa única en todo el sistema (es de la moto).
--   * novedad: vehiculo_id obligatorio (sale ck_novedad_sujeto); urgencia 'emergencia' | 'rutina'.
--   * flota.agencia: las agencias de la cooperativa cuelgan de org_id. asignacion_vehiculo,
--     viaje y capacitacion usan agencia_id en vez de clientes.cliente_agencia.
--   * flota.vehiculo_evento: baja, retiro a taller, reemplazo, traslado (solo se agregan).
--   * Traslado entre cooperativas: flota.vehiculo_org (organizaciones que tuvieron la moto),
--     flota.vehiculo_propiedad (períodos), flota.traslado_vehiculo y flota.trasladar_vehiculo().
--     Las FK compuestas (org_id, vehiculo_id) apuntan a vehiculo_org, no a vehiculo: trasladar
--     no reescribe la historia. Trigger en_propiedad: un hecho nuevo debe caer en un período
--     de esa organización, y en un período cerrado solo escribe SERLOGIN. Vistas
--     flota.v_historial_tecnico_vehiculo (con las novedades abiertas) y flota.v_vehiculo_anterior;
--     el aceite y las llantas se calculan con la historia completa de la moto.
--   * Cooperativa = organización de tipo 'cliente' (registry.v_cooperativa). Las agencias solo se crean
--     en una cooperativa (trigger agencia_en_cooperativa): SERLOGIN indica en cuál.
--   * Traslado y bitácora (015): el evento 'traslado' lleva su traslado_id y ningún otro tipo lo lleva; la baja de
--     una moto escribe su evento 'baja' (trigger baja_evento); el destino de un traslado es una cooperativa o SERLOGIN.
--     Migraciones para bases ya creadas: db/migrations/012_flota_traslados.sql,
--     013_flota_traslados_correcciones.sql, 014_cooperativa_y_agencia.sql y 015_traslado_y_bitacora.sql
-- Cambios 3.1 -> 3.2 (órdenes de trabajo como dominio propio):
--   * Esquema nuevo `ordenes`: orden_trabajo y ot_detalle salen de `inventario`.
--     Mismas columnas, restricciones y triggers; solo cambia el esquema. Las FK a flota
--     (vehiculo, conductor, tipo_servicio) e inventario (bodega/maleta) se mantienen.
--     Funciones: ordenes.trg_ot_ciclo y ordenes.trg_ot_detalle_congelado.
--     Migración para bases ya creadas: db/migrations/011_ordenes_schema.sql
-- Cambios 3.0 -> 3.1 (requerimientos gestión mensual flota/inventario):
--   Tablas nuevas: comun.parametro, comun.informe, comun.cierre_mes,
--     flota.odometro, flota.novedad, flota.modelo_lubricante
--   Columnas nuevas: inventario.categoria.excluida_de_conteo,
--     inventario.movimiento.concepto, inventario.orden_trabajo (+8 mediciones/acta)
--   Vistas nuevas: flota.v_estado_aceite, flota.v_tendencia_llantas
--   Funciones/triggers: trg_odometro_km (actualiza km_actuales y marca retrocesos),
--     bloqueo de escritura en períodos cerrados
--   Auditoría 2026-10-20: las tablas nuevas entran a RLS y a las FK compuestas;
--     cierre_mes con PK (org_id, mes); el aceite se asigna por modelo, no por categoría.
--   Decidido 2026-10-20: una orden consume SOLO de la maleta del técnico. Antes debe
--     existir la transferencia a la maleta; si la maleta no tiene el repuesto, el
--     cierre se rechaza (no hay descuento de respaldo desde la principal).
-- Cambios 2.4 -> 3.0 (separación de bases)
--   * central y oauth salen a la base serlogin_central. Aquí queda:
--       registry  : réplica mínima de organizacion y usuario (para FK y RLS)
--       comun     : archivo, notificacion, configuracion_alerta, audit_log, secuencia
--       comercial : plan, plan_modulo, suscripcion, factura_serlogin, factura_detalle, pago
--       clientes, inventario, flota, incidentes: sin cambios
--   * comercial.plan_modulo guarda el código del módulo (central.modulo está en
--     otra base); lo valida el backend.
-- =====================================================================
-- Cambios 2.3 -> 2.4
--   * Claves foráneas compuestas (org_id, id) en toda relación entre tablas con
--     org_id: la base impide relacionar datos de dos organizaciones, lo único
--     que RLS no cubría. Bloque al final del archivo.
-- Cambios 2.2 -> 2.3
--   Inventario (una sola puerta al stock):
--     * Todo movimiento de stock es un documento inventario.movimiento
--       (inventario_inicial, ingreso, egreso, transferencia, orden_trabajo,
--       venta, ajuste). Al confirmarlo la base escribe el kardex y el stock en
--       la misma operación, bloqueando la fila y rechazando saldos negativos
--       con un mensaje claro. La aplicación no puede escribir kardex ni stock.
--     * Transferencia = egreso en la bodega de origen + ingreso en la de destino.
--       Si el destino es una maleta, el técnico confirma que la recibió.
--     * Bodegas con tipo (principal, maleta, otra); cada técnico tiene su maleta.
--     * Orden de trabajo: técnico y maleta obligatorios; los repuestos se
--       descuentan de la maleta al CERRAR la orden, al costo promedio. Anular
--       una orden cerrada devuelve los repuestos a la maleta.
--     * Compra -> ingreso por líneas a una o varias bodegas, sin pasar de lo facturado.
--     * Conteo físico: carga el stock del sistema, bloquea la bodega mientras dura,
--       exige observación en las diferencias y lo aprueba otra persona; el ajuste
--       se genera solo.
--     * Ventas; costo promedio ponderado; categorías y marcas; decimales de stock a 4.
--     * Se retira inventario.traslado (reemplazado por movimiento tipo transferencia).
--   Correcciones de la revisión del 2026-09-15:
--     * Zona horaria America/Guayaquil.
--     * Comprobante electrónico congelado desde que se emite; totales validados
--       contra las líneas; IVA por línea (0, 5, 15 %).
--     * Pagos con tope en el total y estado calculado desde los pagos.
--     * central.secuencia: numeración por organización sin duplicados ni saltos.
--     * El kilometraje no retrocede. Vehículo dado de baja y conductor inactivo
--       o con licencia vencida no se pueden usar.
--     * Vehículo pasa a 'taller' con una orden abierta y vuelve a 'operativo'.
--     * Sin viajes abiertos duplicados, sin asignaciones, contratos ni
--       suscripciones solapadas, incidente cerrado con fecha.
--     * Auditoría automática en tablas sensibles (central.trg_auditar).
--     * Todas las restricciones con nombre (ck_, uq_, ex_), para traducir errores.
--     * Alertas de GPS no enlazados se guardan; mantenimiento sin duplicados y
--       vista de mantenimientos pendientes.
-- Historial anterior: 2.2 compras desde XML y precios; 2.1 integridad y RLS;
-- 2.0 esquemas clientes e incidentes, Traccar como fuente del rastreo.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS citext;
CREATE EXTENSION IF NOT EXISTS btree_gist;   -- EXCLUDE con rangos de fechas

-- Hora de Ecuador: sin esto, después de las 19:00 la base ya está en el día siguiente.
DO $$ BEGIN
    EXECUTE format('ALTER DATABASE %I SET timezone TO %L', current_database(), 'America/Guayaquil');
END $$;
SET timezone TO 'America/Guayaquil';

CREATE SCHEMA IF NOT EXISTS registry;
CREATE SCHEMA IF NOT EXISTS comun;
CREATE SCHEMA IF NOT EXISTS comercial;
CREATE SCHEMA IF NOT EXISTS clientes;
CREATE SCHEMA IF NOT EXISTS inventario;
CREATE SCHEMA IF NOT EXISTS flota;
CREATE SCHEMA IF NOT EXISTS ordenes;
CREATE SCHEMA IF NOT EXISTS incidentes;
CREATE SCHEMA IF NOT EXISTS app;

-- Contexto de la petición. El backend lo declara al empezar cada transacción:
--   SELECT set_config('app.org_id', '5', true), set_config('app.usuario_id', '42', true);
CREATE OR REPLACE FUNCTION app.org_actual() RETURNS bigint
LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT nullif(current_setting('app.org_id', true), '')::bigint
$$;
CREATE OR REPLACE FUNCTION app.usuario_actual() RETURNS bigint
LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT nullif(current_setting('app.usuario_id', true), '')::bigint
$$;

-- Lee la réplica registry.organizacion. SECURITY DEFINER para no quedar atrapada en su
-- propia política RLS; plpgsql porque la tabla se crea más abajo.
CREATE OR REPLACE FUNCTION app.es_plataforma() RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1 FROM registry.organizacion
        WHERE org_id = app.org_actual() AND tipo = 'serlogin' AND estado = 'activa' AND deleted_at IS NULL);
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_set_updated_at()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;


-- =====================================================================
-- REGISTRY — réplica local de la base central (serlogin_central)
-- Entre bases no hay claves foráneas. Estas dos tablas copian lo mínimo de
-- central.organizacion y central.usuario para que el negocio pueda apuntarles
-- con FK y para que RLS sepa quién es la plataforma. Los ids son los mismos
-- que en la base central y NO se generan aquí: los pone el backend al replicar,
-- en la misma operación que crea o modifica el dato en central.
-- =====================================================================

CREATE TABLE registry.organizacion (
    org_id          BIGINT PRIMARY KEY,   -- = central.organizacion.org_id
    slug            CITEXT NOT NULL,
    nombre          TEXT   NOT NULL,
    tipo            TEXT   NOT NULL CONSTRAINT ck_registry_org_tipo CHECK (tipo IN ('serlogin','segurimax','cliente')),
    estado          TEXT   NOT NULL CONSTRAINT ck_registry_org_estado CHECK (estado IN ('activa','suspendida','baja')),
    deleted_at      TIMESTAMPTZ,
    sincronizado_en TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX uq_registry_org_slug ON registry.organizacion(slug) WHERE deleted_at IS NULL;

-- Las cooperativas (Calceta, Chone, 15 de Abril…): organizaciones de tipo 'cliente'. Una sola definición para la
-- API y los reportes; sin SERLOGIN ni Segurimax. security_invoker: la política de organizacion se aplica sola
-- (una cooperativa se ve a sí misma; SERLOGIN las ve todas).
CREATE VIEW registry.v_cooperativa WITH (security_invoker = true) AS
SELECT org_id, slug, nombre, estado
FROM registry.organizacion
WHERE tipo = 'cliente' AND deleted_at IS NULL;

CREATE TABLE registry.usuario (
    usuario_id      BIGINT PRIMARY KEY,   -- = central.usuario.usuario_id
    org_id          BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    nombres         TEXT   NOT NULL,
    email           CITEXT NOT NULL,
    estado          TEXT   NOT NULL CONSTRAINT ck_registry_usuario_estado CHECK (estado IN ('activo','inactivo','bloqueado')),
    deleted_at      TIMESTAMPTZ,
    sincronizado_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_registry_usuario_org_pk UNIQUE (org_id, usuario_id)
);
CREATE INDEX ix_registry_usuario_org ON registry.usuario(org_id);

-- =====================================================================
-- COMUN — infraestructura que usan todos los módulos
-- =====================================================================

CREATE TABLE comun.notificacion (
    notificacion_id BIGSERIAL PRIMARY KEY,
    usuario_id      BIGINT NOT NULL REFERENCES registry.usuario(usuario_id),
    tipo_evento     TEXT NOT NULL,
    canal           TEXT NOT NULL CONSTRAINT ck_notificacion_canal CHECK (canal IN ('push','email','sms','in_app')),
    referencia_tipo TEXT,
    referencia_id   BIGINT,
    dedup_key       TEXT,
    estado          TEXT NOT NULL DEFAULT 'pendiente'
                         CONSTRAINT ck_notificacion_estado CHECK (estado IN ('pendiente','enviada','fallida','descartada')),
    intentos        INT NOT NULL DEFAULT 0 CONSTRAINT ck_notificacion_intentos CHECK (intentos BETWEEN 0 AND 10),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_notificacion_usuario_estado ON comun.notificacion(usuario_id, estado);
CREATE UNIQUE INDEX uq_notificacion_dedup ON comun.notificacion(usuario_id, dedup_key) WHERE dedup_key IS NOT NULL;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON comun.notificacion
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE comun.configuracion_alerta (
    config_id   BIGSERIAL PRIMARY KEY,
    org_id      BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    usuario_id  BIGINT REFERENCES registry.usuario(usuario_id),   -- NULL = toda la organización
    tipo_evento TEXT NOT NULL,
    canal       TEXT NOT NULL CONSTRAINT ck_config_alerta_canal CHECK (canal IN ('push','email','sms','in_app')),
    activo      BOOLEAN NOT NULL DEFAULT TRUE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON comun.configuracion_alerta
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE comun.audit_log (
    audit_id      BIGSERIAL PRIMARY KEY,
    org_id        BIGINT REFERENCES registry.organizacion(org_id),
    usuario_id    BIGINT REFERENCES registry.usuario(usuario_id),
    entidad       TEXT NOT NULL,   -- esquema.tabla
    entidad_id    BIGINT,
    accion        TEXT NOT NULL CONSTRAINT ck_audit_accion CHECK (accion IN ('insert','update','delete','login','logout','otro')),
    datos_antes   JSONB,
    datos_despues JSONB,
    ip            INET,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_audit_org_fecha ON comun.audit_log(org_id, created_at DESC);
CREATE INDEX ix_audit_entidad   ON comun.audit_log(entidad, entidad_id);

CREATE TABLE comun.archivo (
    archivo_id  BIGSERIAL PRIMARY KEY,
    org_id      BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    entidad     TEXT NOT NULL,
    entidad_id  BIGINT NOT NULL,
    url         TEXT NOT NULL,
    nombre      TEXT,
    mime        TEXT,
    bytes       BIGINT,
    subido_por  BIGINT REFERENCES registry.usuario(usuario_id),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_archivo_entidad ON comun.archivo(entidad, entidad_id);

CREATE TABLE comun.secuencia (
    org_id  BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    clave   TEXT   NOT NULL,
    ultimo  BIGINT NOT NULL DEFAULT 0 CONSTRAINT ck_secuencia_ultimo CHECK (ultimo >= 0),
    CONSTRAINT pk_secuencia PRIMARY KEY (org_id, clave)
);

-- Parámetros configurables del negocio: ciclo de aceite, IVA, avisos (RF-15, RNF-07).
-- Valores globales (sin org_id); los que varían por org usan comun.configuracion_alerta.
CREATE TABLE comun.parametro (
    clave       TEXT PRIMARY KEY,
    valor       TEXT NOT NULL,
    tipo_dato   TEXT NOT NULL CONSTRAINT ck_parametro_tipo CHECK (tipo_dato IN ('int','numeric','text','bool')),
    descripcion TEXT,
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Registro de informes emitidos con su número SRLG (RF-25).
-- El número NO lo asigna la base: el responsable lo confirma y lo escribe aquí.
CREATE TABLE comun.informe (
    informe_id    BIGSERIAL PRIMARY KEY,
    org_id        BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    numero        TEXT,      -- NULL hasta que el responsable confirma; ej. 'INFORME N.º 0013-2026-SRLG'
    tipo          TEXT NOT NULL,   -- INFORME, OFICIO, SOLICITUD, etc.
    fecha_emision DATE NOT NULL DEFAULT CURRENT_DATE,
    asunto        TEXT NOT NULL,
    estado        TEXT NOT NULL DEFAULT 'borrador'
                       CONSTRAINT ck_informe_estado CHECK (estado IN ('borrador','emitido','anulado')),
    archivo_id    BIGINT REFERENCES comun.archivo(archivo_id),
    created_by    BIGINT REFERENCES registry.usuario(usuario_id),
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- UNIQUE normal: varios borradores (numero NULL) conviven; un número emitido no se repite
    CONSTRAINT uq_informe_numero UNIQUE (org_id, numero)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON comun.informe
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Cierre de período mensual (RF-21). Un mes cerrado bloquea toda escritura
-- retroactiva: ningún movimiento, orden, compra ni odómetro puede caer en ese mes.
CREATE TABLE comun.cierre_mes (
    org_id              BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    mes                 DATE NOT NULL,       -- primer día del mes: '2026-09-01'
    fecha_cierre        TIMESTAMPTZ NOT NULL DEFAULT now(),
    cerrado_por         BIGINT NOT NULL REFERENCES registry.usuario(usuario_id),
    ordenes             INT NOT NULL DEFAULT 0,
    unidades_egresadas  NUMERIC(14,4) NOT NULL DEFAULT 0,
    total_consumo       NUMERIC(16,4) NOT NULL DEFAULT 0,
    foto_inventario     JSONB,           -- snapshot del stock al cierre {bodega_id: [{producto_id, cantidad, costo}]}
    huella_sha256       TEXT,            -- hash del snapshot (pg_digest del JSON ordenado)
    acta_archivo_id     BIGINT REFERENCES comun.archivo(archivo_id),
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT pk_cierre_mes PRIMARY KEY (org_id, mes),
    CONSTRAINT ck_cierre_mes_primer_dia CHECK (EXTRACT(day FROM mes) = 1)
);

CREATE OR REPLACE FUNCTION comun.siguiente_numero(p_org bigint, p_clave text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v bigint;
BEGIN
    -- nadie puede consumir números de otra organización
    IF app.org_actual() IS NOT NULL AND p_org <> app.org_actual() AND NOT app.es_plataforma() THEN
        RAISE EXCEPTION 'No se puede numerar documentos de otra organización';
    END IF;
    INSERT INTO comun.secuencia AS s (org_id, clave, ultimo) VALUES (p_org, p_clave, 1)
    ON CONFLICT (org_id, clave) DO UPDATE SET ultimo = s.ultimo + 1
    RETURNING ultimo INTO v;
    RETURN v;
END;
$$;

-- Auditoría automática. Se engancha a las tablas sensibles al final del archivo:
--   CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON <tabla>
--       FOR EACH ROW EXECUTE FUNCTION comun.trg_auditar('<columna pk>');
-- Guarda la fila antes y después, sin secretos, con la organización y el usuario del contexto.
CREATE OR REPLACE FUNCTION comun.trg_auditar()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
    c_secretos CONSTANT text[] := ARRAY['hash_password','token_cifrado','client_secret_hash','valor_hash'];
    v_antes jsonb; v_despues jsonb; v_fila jsonb; v_id bigint;
BEGIN
    IF TG_OP <> 'INSERT' THEN v_antes   := to_jsonb(OLD) - c_secretos; END IF;
    IF TG_OP <> 'DELETE' THEN v_despues := to_jsonb(NEW) - c_secretos; END IF;
    IF TG_OP = 'UPDATE' AND (v_antes - 'updated_at') = (v_despues - 'updated_at') THEN
        RETURN NULL;   -- nada cambió de verdad
    END IF;
    v_fila := coalesce(v_despues, v_antes);
    v_id := (v_fila ->> TG_ARGV[0])::bigint;
    INSERT INTO comun.audit_log(org_id, usuario_id, entidad, entidad_id, accion, datos_antes, datos_despues)
    VALUES (coalesce((v_fila ->> 'org_id')::bigint, NULL),
            -- solo si el usuario del contexto existe: la auditoría nunca debe tumbar la operación
            (SELECT usuario_id FROM registry.usuario WHERE usuario_id = app.usuario_actual()),
            TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME, v_id, lower(TG_OP), v_antes, v_despues);
    RETURN NULL;
END;
$$;


-- =====================================================================
-- COMERCIAL — lo que SERLOGIN vende y cobra a las cooperativas
-- =====================================================================

CREATE TABLE comercial.plan (
    plan_id    BIGSERIAL PRIMARY KEY,
    codigo     TEXT NOT NULL,
    nombre     TEXT NOT NULL,
    precio     NUMERIC(12,2) NOT NULL CONSTRAINT ck_plan_precio CHECK (precio >= 0),
    activo     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_plan_codigo UNIQUE (codigo)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON comercial.plan
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE comercial.plan_modulo (
    pm_id     BIGSERIAL PRIMARY KEY,
    plan_id   BIGINT NOT NULL REFERENCES comercial.plan(plan_id) ON DELETE CASCADE,
    modulo_codigo TEXT NOT NULL,   -- código de central.modulo (otra base): lo valida el backend contra la base central
    CONSTRAINT uq_plan_modulo UNIQUE (plan_id, modulo_codigo)
);

CREATE TABLE comercial.suscripcion (
    suscripcion_id  BIGSERIAL PRIMARY KEY,
    org_id          BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    plan_id         BIGINT NOT NULL REFERENCES comercial.plan(plan_id),
    precio_snapshot NUMERIC(12,2) NOT NULL CONSTRAINT ck_suscripcion_precio CHECK (precio_snapshot >= 0),
    inicio          DATE   NOT NULL,
    fin             DATE,   -- último día de vigencia; NULL = sin fecha de fin
    estado          TEXT   NOT NULL DEFAULT 'vigente'
                           CONSTRAINT ck_suscripcion_estado CHECK (estado IN ('vigente','pausada','cancelada','vencida')),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_suscripcion_fechas CHECK (fin IS NULL OR fin >= inicio),
    -- una organización no puede tener dos suscripciones activas en fechas que se crucen
    CONSTRAINT ex_suscripcion_solape EXCLUDE USING gist
        (org_id WITH =, daterange(inicio, fin, '[]') WITH &&) WHERE (estado IN ('vigente','pausada'))
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON comercial.suscripcion
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE comercial.factura_serlogin (
    factura_id     BIGSERIAL PRIMARY KEY,
    org_id         BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    suscripcion_id BIGINT NOT NULL REFERENCES comercial.suscripcion(suscripcion_id),
    numero         TEXT   NOT NULL,   -- si llega vacío lo asigna la base (FS-00000001)
    subtotal       NUMERIC(12,2) NOT NULL CONSTRAINT ck_factura_subtotal CHECK (subtotal >= 0),
    iva            NUMERIC(12,2) NOT NULL CONSTRAINT ck_factura_iva CHECK (iva >= 0),
    total          NUMERIC(12,2) GENERATED ALWAYS AS (subtotal + iva) STORED,
    -- emitida | parcial | pagada los calcula la base desde los pagos
    estado         TEXT   NOT NULL DEFAULT 'emitida'
                          CONSTRAINT ck_factura_estado CHECK (estado IN ('emitida','pagada','parcial','anulada','vencida')),
    fecha_emision  DATE   NOT NULL DEFAULT CURRENT_DATE,
    fecha_pago     DATE,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_factura_numero UNIQUE (org_id, numero)
);
CREATE INDEX ix_factura_org_fecha ON comercial.factura_serlogin(org_id, fecha_emision DESC);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON comercial.factura_serlogin
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE comercial.factura_detalle (
    detalle_id      BIGSERIAL PRIMARY KEY,
    factura_id      BIGINT NOT NULL REFERENCES comercial.factura_serlogin(factura_id) ON DELETE CASCADE,
    concepto        TEXT   NOT NULL,
    cantidad        NUMERIC(12,2) NOT NULL CONSTRAINT ck_factura_detalle_cantidad CHECK (cantidad > 0),
    precio_unitario NUMERIC(12,2) NOT NULL CONSTRAINT ck_factura_detalle_precio CHECK (precio_unitario >= 0),
    subtotal        NUMERIC(12,2) GENERATED ALWAYS AS (cantidad * precio_unitario) STORED
);

CREATE TABLE comercial.pago (
    pago_id             BIGSERIAL PRIMARY KEY,
    factura_id          BIGINT NOT NULL REFERENCES comercial.factura_serlogin(factura_id),
    monto               NUMERIC(12,2) NOT NULL CONSTRAINT ck_pago_monto CHECK (monto > 0),
    metodo              TEXT NOT NULL CONSTRAINT ck_pago_metodo CHECK (metodo IN
                              ('efectivo','transferencia','tarjeta','cheque','otro')),
    referencia_pasarela TEXT,
    fecha               TIMESTAMPTZ NOT NULL DEFAULT now(),
    registrado_por      BIGINT REFERENCES registry.usuario(usuario_id),
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_pago_factura ON comercial.pago(factura_id);

CREATE OR REPLACE FUNCTION comercial.trg_factura_numero()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.numero IS NULL OR NEW.numero = '' THEN
        NEW.numero := 'FS-' || lpad(comun.siguiente_numero(NEW.org_id, 'factura_serlogin')::text, 8, '0');
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER factura_numero BEFORE INSERT ON comercial.factura_serlogin
    FOR EACH ROW EXECUTE FUNCTION comercial.trg_factura_numero();

CREATE OR REPLACE FUNCTION comercial.trg_pago_saldo()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_factura bigint; v_total numeric; v_estado text; v_pagado numeric; v_numero text;
BEGIN
    FOR v_factura IN
        SELECT DISTINCT f FROM unnest(ARRAY[
            CASE WHEN TG_OP <> 'INSERT' THEN OLD.factura_id END,
            CASE WHEN TG_OP <> 'DELETE' THEN NEW.factura_id END]) AS f WHERE f IS NOT NULL
    LOOP
        SELECT total, estado, numero INTO v_total, v_estado, v_numero
          FROM comercial.factura_serlogin WHERE factura_id = v_factura FOR UPDATE;
        IF v_estado = 'anulada' THEN
            RAISE EXCEPTION 'La factura % está anulada y no admite pagos', v_numero;
        END IF;
        SELECT coalesce(sum(monto), 0) INTO v_pagado FROM comercial.pago WHERE factura_id = v_factura;
        IF v_pagado > v_total THEN
            RAISE EXCEPTION 'La factura % suma pagos por % y su total es %', v_numero, v_pagado, v_total;
        END IF;
        UPDATE comercial.factura_serlogin
           SET estado = CASE WHEN v_pagado = v_total THEN 'pagada'
                             WHEN v_pagado > 0       THEN 'parcial'
                             WHEN estado IN ('pagada','parcial') THEN 'emitida'
                             ELSE estado END,
               fecha_pago = CASE WHEN v_pagado = v_total THEN current_date END
         WHERE factura_id = v_factura;
    END LOOP;
    RETURN NULL;
END;
$$;
CREATE TRIGGER pago_saldo AFTER INSERT OR UPDATE OR DELETE ON comercial.pago
    FOR EACH ROW EXECUTE FUNCTION comercial.trg_pago_saldo();


-- =====================================================================
-- MÓDULO CLIENTES  (cooperativas, agencias, contratos, facturación SRI)
-- =====================================================================

CREATE TABLE clientes.cliente (
    cliente_id     BIGSERIAL PRIMARY KEY,
    org_id         BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    ruc            TEXT NOT NULL,
    razon_social   TEXT NOT NULL,
    nombre_corto   TEXT,
    tipo           TEXT NOT NULL DEFAULT 'juridico'
                        CONSTRAINT ck_cliente_tipo CHECK (tipo IN ('juridico','natural')),
    direccion      TEXT,
    telefono       TEXT,
    email          CITEXT,
    activo         BOOLEAN NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at     TIMESTAMPTZ
);
CREATE INDEX ix_cliente_org ON clientes.cliente(org_id);
CREATE UNIQUE INDEX uq_cliente_ruc ON clientes.cliente(org_id, ruc) WHERE deleted_at IS NULL;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON clientes.cliente
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE clientes.cliente_agencia (
    cliente_agencia_id BIGSERIAL PRIMARY KEY,
    org_id             BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    cliente_id         BIGINT NOT NULL REFERENCES clientes.cliente(cliente_id) ON DELETE CASCADE,
    nombre             TEXT NOT NULL,  -- Matriz, Manta, Bahía, San Isidro...
    direccion          TEXT,
    ciudad             TEXT,
    provincia          TEXT,
    lat                NUMERIC(9,6) CONSTRAINT ck_agencia_lat CHECK (lat BETWEEN -90 AND 90),
    lon                NUMERIC(9,6) CONSTRAINT ck_agencia_lon CHECK (lon BETWEEN -180 AND 180),
    activo             BOOLEAN NOT NULL DEFAULT TRUE,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_agencia_nombre UNIQUE (cliente_id, nombre)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON clientes.cliente_agencia
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE clientes.contacto (
    contacto_id        BIGSERIAL PRIMARY KEY,
    cliente_id         BIGINT NOT NULL REFERENCES clientes.cliente(cliente_id) ON DELETE CASCADE,
    cliente_agencia_id BIGINT REFERENCES clientes.cliente_agencia(cliente_agencia_id),
    nombre             TEXT NOT NULL,
    cargo              TEXT,
    area               TEXT,
    telefono           TEXT,
    email              CITEXT,
    activo             BOOLEAN NOT NULL DEFAULT TRUE,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE clientes.contrato (
    contrato_id     BIGSERIAL PRIMARY KEY,
    org_id          BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    cliente_id      BIGINT NOT NULL REFERENCES clientes.cliente(cliente_id),
    numero          TEXT NOT NULL,
    fecha_firma     DATE,
    inicio          DATE NOT NULL,
    fin             DATE,   -- último día de vigencia
    modalidad_cobro TEXT CONSTRAINT ck_contrato_modalidad CHECK (modalidad_cobro IN ('mensual_fijo','por_unidad','por_evento','mixto')),
    monto_base      NUMERIC(12,2) CONSTRAINT ck_contrato_monto CHECK (monto_base >= 0),
    moneda          CHAR(3) NOT NULL DEFAULT 'USD',
    estado          TEXT NOT NULL DEFAULT 'vigente'
                         CONSTRAINT ck_contrato_estado CHECK (estado IN ('borrador','vigente','suspendido','terminado')),
    observaciones   TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_contrato_numero UNIQUE (org_id, numero),
    CONSTRAINT ck_contrato_fechas CHECK (fin IS NULL OR fin >= inicio),
    -- un cliente no puede tener dos contratos activos en fechas que se crucen
    CONSTRAINT ex_contrato_solape EXCLUDE USING gist
        (cliente_id WITH =, daterange(inicio, fin, '[]') WITH &&) WHERE (estado IN ('vigente','suspendido'))
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON clientes.contrato
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Comprobante electrónico (SRI Ecuador).
-- Ciclo: borrador (editable) -> emitido (firmado y enviado) -> autorizado
--        -> parcial / pagado (lo calcula la base con los pagos y retenciones)
--        -> anulado (final; con cobros no se anula: se emite una nota de crédito)
-- Desde que se emite, el documento no cambia: el SRI lo firmó así.
CREATE TABLE clientes.comprobante (
    comprobante_id      BIGSERIAL PRIMARY KEY,
    org_id              BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    cliente_id          BIGINT NOT NULL REFERENCES clientes.cliente(cliente_id),
    contrato_id         BIGINT REFERENCES clientes.contrato(contrato_id),
    tipo                TEXT NOT NULL CONSTRAINT ck_comprobante_tipo CHECK (tipo IN
                              ('factura','nota_credito','nota_debito','liquidacion','retencion')),
    establecimiento     CHAR(3) NOT NULL CONSTRAINT ck_comprobante_establecimiento CHECK (establecimiento ~ '^[0-9]{3}$'),
    punto_emision       CHAR(3) NOT NULL CONSTRAINT ck_comprobante_punto CHECK (punto_emision ~ '^[0-9]{3}$'),
    secuencial          CHAR(9) NOT NULL CONSTRAINT ck_comprobante_secuencial CHECK (secuencial ~ '^[0-9]{9}$'),  -- vacío: lo asigna la base
    numero_autorizacion TEXT,
    fecha_autorizacion  TIMESTAMPTZ,
    ambiente            TEXT NOT NULL DEFAULT 'produccion'
                             CONSTRAINT ck_comprobante_ambiente CHECK (ambiente IN ('pruebas','produccion')),
    fecha_emision       DATE NOT NULL DEFAULT CURRENT_DATE,
    subtotal            NUMERIC(12,2) NOT NULL DEFAULT 0 CONSTRAINT ck_comprobante_subtotal CHECK (subtotal >= 0),   -- sin impuestos, con descuentos
    descuento           NUMERIC(12,2) NOT NULL DEFAULT 0 CONSTRAINT ck_comprobante_descuento CHECK (descuento >= 0),
    iva                 NUMERIC(12,2) NOT NULL DEFAULT 0 CONSTRAINT ck_comprobante_iva CHECK (iva >= 0),
    total               NUMERIC(12,2) NOT NULL DEFAULT 0,
    estado              TEXT NOT NULL DEFAULT 'borrador'
                             CONSTRAINT ck_comprobante_estado CHECK (estado IN ('borrador','emitido','autorizado','parcial','pagado','anulado')),
    xml_firmado_url     TEXT,
    ride_url            TEXT,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_comprobante_numero UNIQUE (org_id, establecimiento, punto_emision, secuencial, tipo),
    CONSTRAINT ck_comprobante_total CHECK (total = subtotal + iva),
    CONSTRAINT ck_comprobante_autorizacion CHECK (estado NOT IN ('autorizado','parcial','pagado') OR numero_autorizacion IS NOT NULL)
);
CREATE INDEX ix_comprobante_cliente_fecha ON clientes.comprobante(cliente_id, fecha_emision DESC);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON clientes.comprobante
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- IVA por línea: un mismo comprobante puede llevar líneas al 0, 5 y 15 %.
-- El desglose por tarifa sale de clientes.v_comprobante_impuestos.
CREATE TABLE clientes.comprobante_detalle (
    detalle_id      BIGSERIAL PRIMARY KEY,
    comprobante_id  BIGINT NOT NULL REFERENCES clientes.comprobante(comprobante_id) ON DELETE CASCADE,
    codigo          TEXT,
    concepto        TEXT NOT NULL,
    cantidad        NUMERIC(14,4) NOT NULL CONSTRAINT ck_comp_detalle_cantidad CHECK (cantidad > 0),
    precio_unitario NUMERIC(14,6) NOT NULL CONSTRAINT ck_comp_detalle_precio CHECK (precio_unitario >= 0),
    descuento       NUMERIC(12,2) NOT NULL DEFAULT 0 CONSTRAINT ck_comp_detalle_descuento CHECK (descuento >= 0),
    tarifa_iva      NUMERIC(5,2)  NOT NULL DEFAULT 15.00 CONSTRAINT ck_comp_detalle_tarifa CHECK (tarifa_iva BETWEEN 0 AND 100),
    subtotal        NUMERIC(12,2) GENERATED ALWAYS AS (round(cantidad * precio_unitario - descuento, 2)) STORED,
    valor_iva       NUMERIC(12,2) GENERATED ALWAYS AS (round(round(cantidad * precio_unitario - descuento, 2) * tarifa_iva / 100, 2)) STORED,
    CONSTRAINT ck_comp_detalle_descuento_max CHECK (descuento <= round(cantidad * precio_unitario, 2))
);

-- Retenciones que el cliente aplica al pagar
CREATE TABLE clientes.retencion (
    retencion_id     BIGSERIAL PRIMARY KEY,
    comprobante_id   BIGINT NOT NULL REFERENCES clientes.comprobante(comprobante_id),
    tipo             TEXT NOT NULL CONSTRAINT ck_retencion_tipo CHECK (tipo IN ('iva','renta')),
    porcentaje       NUMERIC(5,2)  NOT NULL CONSTRAINT ck_retencion_porcentaje CHECK (porcentaje BETWEEN 0 AND 100),
    base_imponible   NUMERIC(12,2) NOT NULL CONSTRAINT ck_retencion_base CHECK (base_imponible >= 0),
    valor_retenido   NUMERIC(12,2) NOT NULL,
    numero_retencion TEXT,
    fecha            DATE NOT NULL,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_retencion_valor CHECK (abs(round(base_imponible * porcentaje / 100, 2) - valor_retenido) <= 0.01)
);
CREATE INDEX ix_retencion_comprobante ON clientes.retencion(comprobante_id);

CREATE TABLE clientes.pago_cliente (
    pago_id          BIGSERIAL PRIMARY KEY,
    comprobante_id   BIGINT NOT NULL REFERENCES clientes.comprobante(comprobante_id),
    monto            NUMERIC(12,2) NOT NULL CONSTRAINT ck_pago_cliente_monto CHECK (monto > 0),
    metodo           TEXT NOT NULL CONSTRAINT ck_pago_cliente_metodo CHECK (metodo IN
                           ('efectivo','transferencia','cheque','tarjeta','otro')),
    referencia       TEXT,
    fecha            TIMESTAMPTZ NOT NULL DEFAULT now(),
    registrado_por   BIGINT REFERENCES registry.usuario(usuario_id),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_pago_cliente_comprobante ON clientes.pago_cliente(comprobante_id);

-- Secuencial SRI automático (por organización, tipo, establecimiento y punto de emisión).
CREATE OR REPLACE FUNCTION clientes.trg_comprobante_secuencial()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.secuencial IS NULL OR trim(NEW.secuencial) = '' THEN
        NEW.secuencial := lpad(comun.siguiente_numero(NEW.org_id,
            'sri:' || NEW.tipo || ':' || NEW.establecimiento || '-' || NEW.punto_emision)::text, 9, '0');
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER comprobante_secuencial BEFORE INSERT ON clientes.comprobante
    FOR EACH ROW EXECUTE FUNCTION clientes.trg_comprobante_secuencial();

-- Ciclo del comprobante: qué se puede cambiar en cada estado.
CREATE OR REPLACE FUNCTION clientes.trg_comprobante_ciclo()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_lineas int; v_subtotal numeric; v_iva numeric; v_cobrado numeric;
    v_cambios text[];
    v_permitidos text[];
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.estado <> 'borrador' THEN
            RAISE EXCEPTION 'El comprobante %-%-% ya fue emitido y no se puede borrar; se anula con nota de crédito',
                OLD.establecimiento, OLD.punto_emision, OLD.secuencial;
        END IF;
        RETURN OLD;
    END IF;

    IF OLD.estado = 'anulado' THEN
        RAISE EXCEPTION 'El comprobante %-%-% está anulado y no admite cambios', OLD.establecimiento, OLD.punto_emision, OLD.secuencial;
    END IF;

    -- columnas que cambiaron
    SELECT coalesce(array_agg(n.key), '{}') INTO v_cambios
      FROM jsonb_each(to_jsonb(NEW)) n JOIN jsonb_each(to_jsonb(OLD)) o USING (key)
     WHERE n.value IS DISTINCT FROM o.value AND n.key NOT IN ('updated_at');

    v_permitidos := CASE
        WHEN OLD.estado = 'borrador' THEN NULL   -- todo
        WHEN OLD.estado = 'emitido'  THEN ARRAY['estado','numero_autorizacion','fecha_autorizacion','xml_firmado_url','ride_url']
        ELSE ARRAY['estado','ride_url'] END;
    IF v_permitidos IS NOT NULL AND NOT (v_cambios <@ v_permitidos) THEN
        RAISE EXCEPTION 'El comprobante %-%-% ya fue emitido: no se puede cambiar %',
            OLD.establecimiento, OLD.punto_emision, OLD.secuencial, array_to_string(v_cambios, ', ');
    END IF;
    IF OLD.estado IN ('autorizado','parcial','pagado') AND NEW.estado NOT IN ('autorizado','parcial','pagado','anulado') THEN
        RAISE EXCEPTION 'Un comprobante autorizado no vuelve a %', NEW.estado;
    END IF;

    -- al salir de borrador, los totales tienen que cuadrar con las líneas
    IF OLD.estado = 'borrador' AND NEW.estado <> 'borrador' THEN
        SELECT count(*), coalesce(sum(subtotal), 0), coalesce(sum(valor_iva), 0)
          INTO v_lineas, v_subtotal, v_iva
          FROM clientes.comprobante_detalle WHERE comprobante_id = NEW.comprobante_id;
        IF v_lineas = 0 THEN
            RAISE EXCEPTION 'El comprobante no tiene líneas';
        END IF;
        IF abs(v_subtotal - NEW.subtotal) > 0.01 OR abs(v_iva - NEW.iva) > 0.01 * v_lineas THEN
            RAISE EXCEPTION 'Las líneas suman subtotal % e IVA %, pero el comprobante dice % y %',
                v_subtotal, v_iva, NEW.subtotal, NEW.iva;
        END IF;
    END IF;

    -- con cobros no se anula
    IF NEW.estado = 'anulado' THEN
        SELECT coalesce((SELECT sum(monto) FROM clientes.pago_cliente WHERE comprobante_id = NEW.comprobante_id), 0)
             + coalesce((SELECT sum(valor_retenido) FROM clientes.retencion WHERE comprobante_id = NEW.comprobante_id), 0)
          INTO v_cobrado;
        IF v_cobrado > 0 THEN
            RAISE EXCEPTION 'El comprobante tiene cobros por %; en vez de anularlo emite una nota de crédito', v_cobrado;
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER comprobante_ciclo BEFORE UPDATE OR DELETE ON clientes.comprobante
    FOR EACH ROW EXECUTE FUNCTION clientes.trg_comprobante_ciclo();

-- Las líneas solo se tocan en borrador.
CREATE OR REPLACE FUNCTION clientes.trg_comprobante_detalle_congelado()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_estado text;
BEGIN
    SELECT estado INTO v_estado FROM clientes.comprobante
     WHERE comprobante_id = CASE WHEN TG_OP = 'DELETE' THEN OLD.comprobante_id ELSE NEW.comprobante_id END;
    IF v_estado IS NOT NULL AND v_estado <> 'borrador' THEN
        RAISE EXCEPTION 'El comprobante está %: sus líneas ya no se pueden modificar', v_estado;
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;
CREATE TRIGGER comprobante_detalle_congelado BEFORE INSERT OR UPDATE OR DELETE ON clientes.comprobante_detalle
    FOR EACH ROW EXECUTE FUNCTION clientes.trg_comprobante_detalle_congelado();

-- Cobros (pagos + retenciones): nunca más que el total; el estado sale de lo cobrado.
CREATE OR REPLACE FUNCTION clientes.trg_comprobante_saldo()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_id bigint; v_tipo text; v_estado text; v_total numeric; v_cobrado numeric;
BEGIN
    FOR v_id IN
        SELECT DISTINCT c FROM unnest(ARRAY[
            CASE WHEN TG_OP <> 'INSERT' THEN OLD.comprobante_id END,
            CASE WHEN TG_OP <> 'DELETE' THEN NEW.comprobante_id END]) AS c WHERE c IS NOT NULL
    LOOP
        SELECT tipo, estado, total INTO v_tipo, v_estado, v_total
          FROM clientes.comprobante WHERE comprobante_id = v_id FOR UPDATE;
        IF v_tipo <> 'factura' THEN
            RAISE EXCEPTION 'Solo las facturas reciben pagos y retenciones (este comprobante es %)', v_tipo;
        END IF;
        IF v_estado NOT IN ('autorizado','parcial','pagado') THEN
            RAISE EXCEPTION 'La factura debe estar autorizada por el SRI para registrar cobros (está %)', v_estado;
        END IF;
        SELECT coalesce((SELECT sum(monto) FROM clientes.pago_cliente WHERE comprobante_id = v_id), 0)
             + coalesce((SELECT sum(valor_retenido) FROM clientes.retencion WHERE comprobante_id = v_id), 0)
          INTO v_cobrado;
        IF v_cobrado > v_total THEN
            RAISE EXCEPTION 'Pagos y retenciones suman % y la factura es por %', v_cobrado, v_total;
        END IF;
        UPDATE clientes.comprobante
           SET estado = CASE WHEN v_cobrado = v_total THEN 'pagado'
                             WHEN v_cobrado > 0       THEN 'parcial'
                             ELSE 'autorizado' END
         WHERE comprobante_id = v_id AND estado IS DISTINCT FROM
               CASE WHEN v_cobrado = v_total THEN 'pagado' WHEN v_cobrado > 0 THEN 'parcial' ELSE 'autorizado' END;
    END LOOP;
    RETURN NULL;
END;
$$;
CREATE TRIGGER pago_cliente_saldo AFTER INSERT OR UPDATE OR DELETE ON clientes.pago_cliente
    FOR EACH ROW EXECUTE FUNCTION clientes.trg_comprobante_saldo();
CREATE TRIGGER retencion_saldo AFTER INSERT OR UPDATE OR DELETE ON clientes.retencion
    FOR EACH ROW EXECUTE FUNCTION clientes.trg_comprobante_saldo();

-- Desglose de impuestos por tarifa (0 %, 5 %, 15 %...), como lo pide el XML del SRI.
CREATE VIEW clientes.v_comprobante_impuestos WITH (security_invoker = true) AS
SELECT comprobante_id, tarifa_iva, sum(subtotal) AS base_imponible, sum(valor_iva) AS valor_iva
FROM clientes.comprobante_detalle
GROUP BY comprobante_id, tarifa_iva;


-- =====================================================================
-- MÓDULO INVENTARIO
--
-- Flujo: compra (factura del proveedor) -> ingreso a la bodega principal
--        -> transferencia a la maleta del técnico -> orden de trabajo (consume
--        de la maleta al cerrarse) -> lo que sobra vuelve a la principal.
--
-- Una sola puerta al stock: la aplicación NUNCA escribe inventario.kardex ni
-- inventario.stock. Crea un inventario.movimiento con sus líneas y lo confirma;
-- al confirmarlo la base escribe el kardex y el stock en la misma operación,
-- bloqueando la fila de stock y rechazando cualquier saldo negativo con un
-- mensaje que dice bodega, producto, disponible y pedido.
-- =====================================================================

CREATE TABLE inventario.categoria (
    categoria_id        BIGSERIAL PRIMARY KEY,
    org_id              BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    nombre              TEXT NOT NULL,
    activo              BOOLEAN NOT NULL DEFAULT TRUE,
    -- TRUE: excluye esta categoría de proyecciones de compra, listas de requerimientos
    -- e indicadores de consumo mensual (ej. herramientas, activos fijos, equipos electrónicos).
    excluida_de_conteo  BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT uq_categoria_nombre UNIQUE (org_id, nombre)
);

CREATE TABLE inventario.marca (
    marca_id BIGSERIAL PRIMARY KEY,
    org_id   BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    nombre   TEXT NOT NULL,
    activo   BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_marca_nombre UNIQUE (org_id, nombre)
);

-- Bodegas. Una principal por organización; una maleta por técnico.
CREATE TABLE inventario.bodega (
    bodega_id      BIGSERIAL PRIMARY KEY,
    org_id         BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    codigo         TEXT NOT NULL,
    nombre         TEXT NOT NULL,
    tipo           TEXT NOT NULL DEFAULT 'principal'
                        CONSTRAINT ck_bodega_tipo CHECK (tipo IN ('principal','maleta','otra')),
    responsable_id BIGINT REFERENCES registry.usuario(usuario_id),   -- el técnico dueño de la maleta
    direccion      TEXT,
    activo         BOOLEAN NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_bodega_codigo UNIQUE (org_id, codigo),
    CONSTRAINT ck_bodega_maleta_responsable CHECK (tipo <> 'maleta' OR responsable_id IS NOT NULL)
);
CREATE UNIQUE INDEX uq_bodega_principal ON inventario.bodega(org_id) WHERE tipo = 'principal' AND activo;
CREATE UNIQUE INDEX uq_bodega_maleta_tecnico ON inventario.bodega(responsable_id) WHERE tipo = 'maleta' AND activo;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON inventario.bodega
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Los productos se registran a mano, antes de cualquier compra.
CREATE TABLE inventario.producto (
    producto_id      BIGSERIAL PRIMARY KEY,
    org_id           BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    codigo           TEXT NOT NULL,
    nombre           TEXT NOT NULL,
    tipo             TEXT NOT NULL DEFAULT 'inventario'
                          CONSTRAINT ck_producto_tipo CHECK (tipo IN ('inventario','servicio')),  -- servicio: no controla stock
    categoria_id     BIGINT REFERENCES inventario.categoria(categoria_id),
    marca_id         BIGINT REFERENCES inventario.marca(marca_id),
    referencia       TEXT,   -- número de parte del fabricante
    unidad_medida    TEXT NOT NULL DEFAULT 'unidad'
                          CONSTRAINT ck_producto_unidad CHECK (unidad_medida IN ('unidad','par','juego','litro','galon','kilogramo','metro')),
    tarifa_iva       NUMERIC(5,2) NOT NULL DEFAULT 15.00 CONSTRAINT ck_producto_iva CHECK (tarifa_iva BETWEEN 0 AND 100),
    -- costos: los mantiene la base, no se editan
    costo_promedio   NUMERIC(14,6) NOT NULL DEFAULT 0 CONSTRAINT ck_producto_costo_prom CHECK (costo_promedio >= 0),
    precio_costo_ult NUMERIC(14,6) NOT NULL DEFAULT 0 CONSTRAINT ck_producto_costo_ult CHECK (precio_costo_ult >= 0),
    precio_venta     NUMERIC(12,2) CONSTRAINT ck_producto_precio_venta CHECK (precio_venta >= 0),  -- sin IVA; NULL = no se vende
    stock_min        NUMERIC(14,4) NOT NULL DEFAULT 0 CONSTRAINT ck_producto_stock_min CHECK (stock_min >= 0),
    stock_max        NUMERIC(14,4) CONSTRAINT ck_producto_stock_max CHECK (stock_max IS NULL OR stock_max >= stock_min),
    activo           BOOLEAN NOT NULL DEFAULT TRUE,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_producto_codigo UNIQUE (org_id, codigo)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON inventario.producto
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Saldo actual por producto y bodega. Lo escribe solo el kardex.
CREATE TABLE inventario.stock (
    stock_id       BIGSERIAL PRIMARY KEY,
    org_id         BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    producto_id    BIGINT NOT NULL REFERENCES inventario.producto(producto_id),
    bodega_id      BIGINT NOT NULL REFERENCES inventario.bodega(bodega_id),
    cantidad       NUMERIC(14,4) NOT NULL DEFAULT 0 CONSTRAINT ck_stock_no_negativo CHECK (cantidad >= 0),
    actualizado_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_stock_producto_bodega UNIQUE (producto_id, bodega_id)
);
CREATE INDEX ix_stock_org ON inventario.stock(org_id);

-- El libro de movimientos. Solo inserta el trigger de confirmación; append-only.
CREATE TABLE inventario.kardex (
    kardex_id       BIGSERIAL PRIMARY KEY,
    org_id          BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    producto_id     BIGINT NOT NULL REFERENCES inventario.producto(producto_id),
    bodega_id       BIGINT NOT NULL REFERENCES inventario.bodega(bodega_id),
    tipo            TEXT NOT NULL CONSTRAINT ck_kardex_tipo CHECK (tipo IN
                          ('inventario_inicial','ingreso','egreso','transferencia','orden_trabajo','venta','ajuste')),
    signo           SMALLINT NOT NULL CONSTRAINT ck_kardex_signo CHECK (signo IN (1, -1)),
    cantidad        NUMERIC(14,4) NOT NULL CONSTRAINT ck_kardex_cantidad CHECK (cantidad > 0),  -- siempre positiva; el signo dice si entra o sale
    costo_unitario  NUMERIC(14,6) NOT NULL CONSTRAINT ck_kardex_costo CHECK (costo_unitario >= 0),
    saldo_cantidad  NUMERIC(14,4) NOT NULL CONSTRAINT ck_kardex_saldo CHECK (saldo_cantidad >= 0),
    saldo_valor     NUMERIC(16,4) NOT NULL,
    movimiento_id   BIGINT NOT NULL,   -- FK más abajo
    documento       TEXT NOT NULL,     -- número del movimiento, para leer el kardex sin JOIN
    creado_en       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_kardex_prod_bodega_fecha ON inventario.kardex(producto_id, bodega_id, kardex_id DESC);
CREATE INDEX ix_kardex_org_fecha ON inventario.kardex(org_id, creado_en DESC);

CREATE OR REPLACE FUNCTION inventario.trg_kardex_inmutable()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'El kardex es un libro: no se edita ni se borra. Un error se corrige con un ajuste.';
END;
$$;
CREATE TRIGGER kardex_inmutable BEFORE UPDATE OR DELETE ON inventario.kardex
    FOR EACH ROW EXECUTE FUNCTION inventario.trg_kardex_inmutable();

CREATE TABLE inventario.proveedor (
    proveedor_id     BIGSERIAL PRIMARY KEY,
    org_id           BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    ruc              TEXT NOT NULL CONSTRAINT ck_proveedor_ruc CHECK (ruc ~ '^[0-9]{10,13}$'),
    nombre           TEXT NOT NULL,   -- razón social, como en la factura
    nombre_comercial TEXT,
    telefono         TEXT,
    email            CITEXT,
    activo           BOOLEAN NOT NULL DEFAULT TRUE,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_proveedor_ruc UNIQUE (org_id, ruc)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON inventario.proveedor
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Código con que el proveedor factura -> nuestro producto. La primera vez se
-- asigna a mano; las siguientes facturas del mismo proveedor lo reconocen solas.
CREATE TABLE inventario.proveedor_producto (
    proveedor_producto_id BIGSERIAL PRIMARY KEY,
    org_id                BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    proveedor_id          BIGINT NOT NULL REFERENCES inventario.proveedor(proveedor_id),
    codigo_proveedor      TEXT NOT NULL,
    descripcion_proveedor TEXT,
    producto_id           BIGINT NOT NULL REFERENCES inventario.producto(producto_id),
    factor_conversion     NUMERIC(12,4) NOT NULL DEFAULT 1 CONSTRAINT ck_prov_producto_factor CHECK (factor_conversion > 0),  -- caja x12 = 12
    activo                BOOLEAN NOT NULL DEFAULT TRUE,
    created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_prov_producto_codigo UNIQUE (proveedor_id, codigo_proveedor)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON inventario.proveedor_producto
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- ── Compra: la factura del proveedor ──────────────────────────────────
-- Se registra cargando el XML o consultando al SRI por la clave de acceso.
-- Ciclo: pendiente (registrada) -> recibida (todas sus líneas ingresaron a
--        bodega con movimientos tipo ingreso) -> anulada (solo sin ingresos).
-- El ingreso a bodega es OTRO documento (movimiento), por líneas, a una o varias
-- bodegas, y nunca por más de lo facturado.
CREATE TABLE inventario.compra (
    compra_id           BIGSERIAL PRIMARY KEY,
    org_id              BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    proveedor_id        BIGINT NOT NULL REFERENCES inventario.proveedor(proveedor_id),
    origen              TEXT NOT NULL CONSTRAINT ck_compra_origen CHECK (origen IN ('xml','clave_acceso','manual')),
    clave_acceso        CHAR(49) CONSTRAINT ck_compra_clave_acceso CHECK (clave_acceso ~ '^[0-9]{49}$'),
    numero_autorizacion TEXT,
    fecha_autorizacion  TIMESTAMPTZ,
    ambiente            TEXT CONSTRAINT ck_compra_ambiente CHECK (ambiente IN ('pruebas','produccion')),
    establecimiento     CHAR(3) CONSTRAINT ck_compra_establecimiento CHECK (establecimiento ~ '^[0-9]{3}$'),
    punto_emision       CHAR(3) CONSTRAINT ck_compra_punto CHECK (punto_emision ~ '^[0-9]{3}$'),
    secuencial          CHAR(9) CONSTRAINT ck_compra_secuencial CHECK (secuencial ~ '^[0-9]{9}$'),
    numero_factura      TEXT NOT NULL,
    fecha               DATE NOT NULL,
    subtotal            NUMERIC(12,2) NOT NULL DEFAULT 0 CONSTRAINT ck_compra_subtotal CHECK (subtotal >= 0),
    descuento           NUMERIC(12,2) NOT NULL DEFAULT 0 CONSTRAINT ck_compra_descuento CHECK (descuento >= 0),
    iva                 NUMERIC(12,2) NOT NULL DEFAULT 0 CONSTRAINT ck_compra_iva CHECK (iva >= 0),
    total               NUMERIC(12,2) NOT NULL DEFAULT 0 CONSTRAINT ck_compra_total CHECK (total >= 0),
    estado              TEXT NOT NULL DEFAULT 'pendiente'
                             CONSTRAINT ck_compra_estado CHECK (estado IN ('pendiente','recibida','anulada')),
    registrado_por      BIGINT REFERENCES registry.usuario(usuario_id),
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_compra_sri CHECK (origen = 'manual' OR (clave_acceso IS NOT NULL AND numero_autorizacion IS NOT NULL
           AND establecimiento IS NOT NULL AND punto_emision IS NOT NULL AND secuencial IS NOT NULL AND ambiente = 'produccion')),
    CONSTRAINT ck_compra_numero_factura CHECK (establecimiento IS NULL
           OR numero_factura = establecimiento || '-' || punto_emision || '-' || secuencial)
);
CREATE INDEX ix_compra_org_fecha ON inventario.compra(org_id, fecha DESC);
CREATE UNIQUE INDEX uq_compra_clave_acceso ON inventario.compra(org_id, clave_acceso)
    WHERE clave_acceso IS NOT NULL AND estado <> 'anulada';
CREATE UNIQUE INDEX uq_compra_numero ON inventario.compra(org_id, proveedor_id, numero_factura)
    WHERE estado <> 'anulada';
CREATE TRIGGER set_updated_at BEFORE UPDATE ON inventario.compra
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE inventario.compra_detalle (
    detalle_id            BIGSERIAL PRIMARY KEY,
    compra_id             BIGINT NOT NULL REFERENCES inventario.compra(compra_id) ON DELETE CASCADE,
    producto_id           BIGINT REFERENCES inventario.producto(producto_id),   -- vacío hasta asignarlo
    codigo_proveedor      TEXT,
    descripcion_proveedor TEXT NOT NULL,
    cantidad              NUMERIC(14,4) NOT NULL CONSTRAINT ck_compra_detalle_cantidad CHECK (cantidad > 0),   -- en unidad del proveedor
    precio_unitario       NUMERIC(14,6) NOT NULL CONSTRAINT ck_compra_detalle_precio CHECK (precio_unitario >= 0),
    descuento             NUMERIC(12,2) NOT NULL DEFAULT 0 CONSTRAINT ck_compra_detalle_descuento CHECK (descuento >= 0),
    total_sin_impuesto    NUMERIC(12,2) NOT NULL CONSTRAINT ck_compra_detalle_total CHECK (total_sin_impuesto >= 0),
    tarifa_iva            NUMERIC(5,2)  NOT NULL DEFAULT 15.00 CONSTRAINT ck_compra_detalle_tarifa CHECK (tarifa_iva BETWEEN 0 AND 100),
    valor_iva             NUMERIC(12,2) NOT NULL DEFAULT 0 CONSTRAINT ck_compra_detalle_iva CHECK (valor_iva >= 0),
    factor_conversion     NUMERIC(12,4) NOT NULL DEFAULT 1 CONSTRAINT ck_compra_detalle_factor CHECK (factor_conversion > 0),
    cantidad_base         NUMERIC(18,4) GENERATED ALWAYS AS (cantidad * factor_conversion) STORED,
    -- lo que costó cada unidad nuestra, sin IVA y con descuento: la cifra del control de precios
    costo_unitario_base   NUMERIC(18,6) GENERATED ALWAYS AS (round(total_sin_impuesto / (cantidad * factor_conversion), 6)) STORED,
    CONSTRAINT ck_compra_detalle_cuadre CHECK (abs(round(cantidad * precio_unitario - descuento, 2) - total_sin_impuesto) <= 0.01)
);

-- ── Movimientos: la única puerta al stock ─────────────────────────────
-- Tipos: inventario_inicial | ingreso (de una compra o suelto) | egreso (baja,
-- devolución al proveedor) | transferencia (origen -> destino) | orden_trabajo
-- (lo genera el cierre de la OT) | venta | ajuste (lo genera un conteo aprobado).
-- Ciclo: borrador -> confirmado (escribe kardex y stock; ya no se edita)
--        Una transferencia a una maleta queda 'por_confirmar' hasta que el
--        técnico la recibe: el stock ya salió del origen y espera en tránsito.
--        -> anulado: solo desde borrador o por_confirmar (devuelve lo que salió).
CREATE TABLE inventario.movimiento (
    movimiento_id     BIGSERIAL PRIMARY KEY,
    org_id            BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    tipo              TEXT NOT NULL CONSTRAINT ck_movimiento_tipo CHECK (tipo IN
                           ('inventario_inicial','ingreso','egreso','transferencia','orden_trabajo','venta','ajuste')),
    numero            TEXT NOT NULL,   -- vacío: lo asigna la base (ING-00000001, TRF-..., EGR-...)
    fecha             DATE NOT NULL DEFAULT CURRENT_DATE,
    estado            TEXT NOT NULL DEFAULT 'borrador'
                           CONSTRAINT ck_movimiento_estado CHECK (estado IN ('borrador','por_confirmar','confirmado','anulado')),
    bodega_origen_id  BIGINT REFERENCES inventario.bodega(bodega_id),   -- de dónde sale (egreso, transferencia, OT, venta)
    bodega_destino_id BIGINT REFERENCES inventario.bodega(bodega_id),   -- a dónde entra (inicial, ingreso, transferencia)
    compra_id         BIGINT REFERENCES inventario.compra(compra_id),   -- ingreso que viene de una compra
    orden_id          BIGINT,                                           -- FK a orden_trabajo más abajo
    conteo_id         BIGINT,                                           -- FK a conteo más abajo
    observacion       TEXT,
    concepto          TEXT,   -- descripción libre para compras locales sin clave de acceso SRI
    creado_por        BIGINT REFERENCES registry.usuario(usuario_id),
    confirmado_por    BIGINT REFERENCES registry.usuario(usuario_id),
    confirmado_en     TIMESTAMPTZ,
    recibido_por      BIGINT REFERENCES registry.usuario(usuario_id),   -- el técnico que confirmó la maleta
    recibido_en       TIMESTAMPTZ,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_movimiento_numero UNIQUE (org_id, numero),
    CONSTRAINT ck_movimiento_bodegas CHECK (
        (tipo IN ('inventario_inicial','ingreso')   AND bodega_destino_id IS NOT NULL AND bodega_origen_id IS NULL) OR
        (tipo IN ('egreso','orden_trabajo','venta') AND bodega_origen_id  IS NOT NULL AND bodega_destino_id IS NULL) OR
        (tipo = 'transferencia' AND bodega_origen_id IS NOT NULL AND bodega_destino_id IS NOT NULL AND bodega_origen_id <> bodega_destino_id) OR
        (tipo = 'ajuste' AND bodega_origen_id IS NULL AND bodega_destino_id IS NOT NULL)),
    CONSTRAINT ck_movimiento_referencias CHECK (
        (compra_id IS NULL OR tipo = 'ingreso') AND
        (orden_id  IS NULL OR tipo = 'orden_trabajo') AND
        (conteo_id IS NULL OR tipo = 'ajuste')),
    CONSTRAINT ck_movimiento_por_confirmar CHECK (estado <> 'por_confirmar' OR tipo = 'transferencia')
);
CREATE INDEX ix_movimiento_org_fecha ON inventario.movimiento(org_id, fecha DESC);
CREATE INDEX ix_movimiento_estado ON inventario.movimiento(org_id, estado) WHERE estado IN ('borrador','por_confirmar');
CREATE TRIGGER set_updated_at BEFORE UPDATE ON inventario.movimiento
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE inventario.movimiento_detalle (
    detalle_id       BIGSERIAL PRIMARY KEY,
    movimiento_id    BIGINT NOT NULL REFERENCES inventario.movimiento(movimiento_id) ON DELETE CASCADE,
    producto_id      BIGINT NOT NULL REFERENCES inventario.producto(producto_id),
    cantidad         NUMERIC(14,4) NOT NULL CONSTRAINT ck_mov_detalle_cantidad CHECK (cantidad <> 0),  -- negativa solo en ajustes
    -- costo unitario: obligatorio en inicial e ingresos sueltos; en los demás lo pone la base
    costo_unitario   NUMERIC(14,6) CONSTRAINT ck_mov_detalle_costo CHECK (costo_unitario >= 0),
    compra_detalle_id BIGINT REFERENCES inventario.compra_detalle(detalle_id),   -- de qué línea de la factura viene
    precio_venta     NUMERIC(12,2) CONSTRAINT ck_mov_detalle_precio_venta CHECK (precio_venta >= 0),
    observacion      TEXT,
    CONSTRAINT uq_mov_detalle_producto UNIQUE (movimiento_id, producto_id)
);
ALTER TABLE inventario.kardex ADD CONSTRAINT fk_kardex_movimiento
    FOREIGN KEY (movimiento_id) REFERENCES inventario.movimiento(movimiento_id);
CREATE INDEX ix_kardex_movimiento ON inventario.kardex(movimiento_id);

-- ── Conteo físico ─────────────────────────────────────────────────────
-- Se abre sobre una bodega: la base carga el stock del sistema y bloquea la
-- bodega (ningún movimiento confirma contra ella mientras dure). Se registra lo
-- contado; toda diferencia necesita observación. Lo aprueba otra persona, y al
-- aprobarlo la base genera el movimiento de ajuste.
CREATE TABLE inventario.conteo (
    conteo_id     BIGSERIAL PRIMARY KEY,
    org_id        BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    bodega_id     BIGINT NOT NULL REFERENCES inventario.bodega(bodega_id),
    numero        TEXT NOT NULL,
    estado        TEXT NOT NULL DEFAULT 'abierto'
                       CONSTRAINT ck_conteo_estado CHECK (estado IN ('abierto','contado','aprobado','rechazado')),
    contado_por   BIGINT REFERENCES registry.usuario(usuario_id),
    contado_en    TIMESTAMPTZ,
    aprobado_por  BIGINT REFERENCES registry.usuario(usuario_id),
    aprobado_en   TIMESTAMPTZ,
    observacion   TEXT,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_conteo_numero UNIQUE (org_id, numero),
    CONSTRAINT ck_conteo_aprobador_distinto CHECK (aprobado_por IS NULL OR aprobado_por <> contado_por)
);
CREATE UNIQUE INDEX uq_conteo_abierto ON inventario.conteo(bodega_id) WHERE estado IN ('abierto','contado');
CREATE TRIGGER set_updated_at BEFORE UPDATE ON inventario.conteo
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE inventario.conteo_detalle (
    detalle_id        BIGSERIAL PRIMARY KEY,
    conteo_id         BIGINT NOT NULL REFERENCES inventario.conteo(conteo_id) ON DELETE CASCADE,
    producto_id       BIGINT NOT NULL REFERENCES inventario.producto(producto_id),
    cantidad_sistema  NUMERIC(14,4) NOT NULL,   -- la carga la base al abrir
    cantidad_contada  NUMERIC(14,4) CONSTRAINT ck_conteo_detalle_contada CHECK (cantidad_contada >= 0),
    diferencia        NUMERIC(14,4) GENERATED ALWAYS AS (cantidad_contada - cantidad_sistema) STORED,
    observacion       TEXT,
    CONSTRAINT uq_conteo_detalle_producto UNIQUE (conteo_id, producto_id)
);

-- ── Orden de trabajo ──────────────────────────────────────────────────
-- Ciclo: abierta -> en_proceso -> cerrada (descuenta los repuestos de la maleta
--        del técnico, al costo promedio, y registra el mantenimiento) -> anulada
--        (si estaba cerrada, devuelve los repuestos a la maleta).
CREATE TABLE ordenes.orden_trabajo (
    orden_id         BIGSERIAL PRIMARY KEY,
    org_id           BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    numero           TEXT NOT NULL,                   -- vacío: OT-2026-00001
    vehiculo_id      BIGINT NOT NULL,                 -- FK diferida a flota
    tipo_servicio_id BIGINT NOT NULL,                 -- FK diferida a flota
    tecnico_id       BIGINT NOT NULL REFERENCES registry.usuario(usuario_id),
    maleta_id        BIGINT NOT NULL REFERENCES inventario.bodega(bodega_id),   -- de dónde salen los repuestos
    conductor_id     BIGINT,                          -- quien entregó la unidad; FK diferida
    estado           TEXT NOT NULL DEFAULT 'abierta'
                          CONSTRAINT ck_ot_estado CHECK (estado IN ('abierta','en_proceso','cerrada','anulada')),
    km_apertura      INT NOT NULL CONSTRAINT ck_ot_km_apertura CHECK (km_apertura >= 0),
    km_cierre        INT CONSTRAINT ck_ot_km_cierre CHECK (km_cierre >= km_apertura),
    fecha_apertura   TIMESTAMPTZ NOT NULL DEFAULT now(),
    fecha_cierre     TIMESTAMPTZ,
    -- Mediciones tomadas en el acta (RF-01)
    mm_llanta_del    NUMERIC(4,1) CONSTRAINT ck_ot_mm_del CHECK (mm_llanta_del > 0),   -- milímetros llanta delantera
    mm_llanta_tra    NUMERIC(4,1) CONSTRAINT ck_ot_mm_tra CHECK (mm_llanta_tra > 0),   -- milímetros llanta trasera
    bateria_v        NUMERIC(5,2) CONSTRAINT ck_ot_bateria CHECK (bateria_v > 0),      -- voltaje batería
    compresion_psi   NUMERIC(6,2) CONSTRAINT ck_ot_compresion CHECK (compresion_psi > 0),
    bujia_kohm       NUMERIC(6,2) CONSTRAINT ck_ot_bujia CHECK (bujia_kohm >= 0),
    -- Técnico externo (nombre del proveedor de servicio en el acta)
    tecnico_externo  TEXT,
    -- PDF del acta de mantenimiento; las fotos van en comun.archivo (RF-03)
    acta_archivo_id  BIGINT REFERENCES comun.archivo(archivo_id),
    -- TRUE cuando falta PDF, fotos o repuestos; el sistema lo marca y el responsable lo resuelve (RF-04)
    incompleta       BOOLEAN NOT NULL DEFAULT FALSE,
    observacion      TEXT,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_ot_numero UNIQUE (org_id, numero),
    CONSTRAINT ck_ot_cierre CHECK (estado <> 'cerrada' OR (km_cierre IS NOT NULL AND fecha_cierre IS NOT NULL)),
    CONSTRAINT ck_ot_fechas CHECK (fecha_cierre IS NULL OR fecha_cierre >= fecha_apertura)
);
CREATE INDEX ix_ot_org_estado ON ordenes.orden_trabajo(org_id, estado);
-- un vehículo no puede estar en dos órdenes abiertas
CREATE UNIQUE INDEX uq_ot_vehiculo_abierta ON ordenes.orden_trabajo(vehiculo_id) WHERE estado IN ('abierta','en_proceso');
CREATE TRIGGER set_updated_at BEFORE UPDATE ON ordenes.orden_trabajo
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE ordenes.ot_detalle (
    detalle_id  BIGSERIAL PRIMARY KEY,
    orden_id    BIGINT NOT NULL REFERENCES ordenes.orden_trabajo(orden_id) ON DELETE CASCADE,
    tipo        TEXT NOT NULL CONSTRAINT ck_ot_detalle_tipo CHECK (tipo IN ('producto','servicio','mano_obra')),
    producto_id BIGINT REFERENCES inventario.producto(producto_id),
    descripcion TEXT,
    cantidad    NUMERIC(14,4) NOT NULL CONSTRAINT ck_ot_detalle_cantidad CHECK (cantidad > 0),
    costo       NUMERIC(14,6) NOT NULL DEFAULT 0 CONSTRAINT ck_ot_detalle_costo CHECK (costo >= 0),  -- en repuestos lo pone la base al cerrar
    CONSTRAINT ck_ot_detalle_contenido CHECK (
        (tipo = 'producto' AND producto_id IS NOT NULL) OR
        (tipo IN ('servicio','mano_obra') AND descripcion IS NOT NULL AND producto_id IS NULL)),
    CONSTRAINT uq_ot_detalle_producto UNIQUE (orden_id, producto_id)
);

ALTER TABLE inventario.movimiento
    ADD CONSTRAINT fk_movimiento_orden  FOREIGN KEY (orden_id)  REFERENCES ordenes.orden_trabajo(orden_id),
    ADD CONSTRAINT fk_movimiento_conteo FOREIGN KEY (conteo_id) REFERENCES inventario.conteo(conteo_id);

CREATE TABLE inventario.solicitud_compra (
    solicitud_id   BIGSERIAL PRIMARY KEY,
    org_id         BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    solicitante_id BIGINT NOT NULL REFERENCES registry.usuario(usuario_id),
    estado         TEXT NOT NULL DEFAULT 'pendiente'
                        CONSTRAINT ck_solicitud_estado CHECK (estado IN ('pendiente','aprobada','rechazada','ejecutada')),
    prioridad      TEXT NOT NULL DEFAULT 'normal'
                        CONSTRAINT ck_solicitud_prioridad CHECK (prioridad IN ('baja','normal','alta','urgente')),
    aprobado_por   BIGINT REFERENCES registry.usuario(usuario_id),
    aprobado_en    TIMESTAMPTZ,
    motivo_rechazo TEXT,
    compra_id      BIGINT REFERENCES inventario.compra(compra_id),   -- la compra que la ejecutó
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_solicitud_rechazo CHECK (estado <> 'rechazada' OR motivo_rechazo IS NOT NULL),
    CONSTRAINT ck_solicitud_ejecutada CHECK (estado <> 'ejecutada' OR compra_id IS NOT NULL)
);
CREATE INDEX ix_sol_compra_org_estado ON inventario.solicitud_compra(org_id, estado);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON inventario.solicitud_compra
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE inventario.solicitud_compra_linea (
    linea_id     BIGSERIAL PRIMARY KEY,
    solicitud_id BIGINT NOT NULL REFERENCES inventario.solicitud_compra(solicitud_id) ON DELETE CASCADE,
    producto_id  BIGINT NOT NULL REFERENCES inventario.producto(producto_id),
    cantidad     NUMERIC(14,4) NOT NULL CONSTRAINT ck_sc_linea_cantidad CHECK (cantidad > 0),
    CONSTRAINT uq_sc_linea_producto UNIQUE (solicitud_id, producto_id)
);


-- ── Lógica de inventario ──────────────────────────────────────────────

-- Numeración automática de movimientos, conteos y órdenes.
CREATE OR REPLACE FUNCTION inventario.trg_numerar()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_prefijo text; v_clave text;
BEGIN
    IF NEW.numero IS NOT NULL AND NEW.numero <> '' THEN RETURN NEW; END IF;
    IF TG_TABLE_NAME = 'movimiento' THEN
        v_prefijo := CASE NEW.tipo WHEN 'inventario_inicial' THEN 'INI' WHEN 'ingreso' THEN 'ING'
                        WHEN 'egreso' THEN 'EGR' WHEN 'transferencia' THEN 'TRF' WHEN 'orden_trabajo' THEN 'CON'
                        WHEN 'venta' THEN 'VEN' ELSE 'AJU' END;
        v_clave := 'movimiento:' || NEW.tipo;
    ELSIF TG_TABLE_NAME = 'conteo' THEN
        v_prefijo := 'CNT'; v_clave := 'conteo';
    ELSE
        v_prefijo := 'OT-' || to_char(NEW.fecha_apertura, 'YYYY'); v_clave := 'orden_trabajo:' || to_char(NEW.fecha_apertura, 'YYYY');
    END IF;
    NEW.numero := v_prefijo || '-' || lpad(comun.siguiente_numero(NEW.org_id, v_clave)::text,
                  CASE WHEN TG_TABLE_NAME = 'orden_trabajo' THEN 5 ELSE 8 END, '0');
    RETURN NEW;
END;
$$;
CREATE TRIGGER numerar BEFORE INSERT ON inventario.movimiento    FOR EACH ROW EXECUTE FUNCTION inventario.trg_numerar();
CREATE TRIGGER numerar BEFORE INSERT ON inventario.conteo        FOR EACH ROW EXECUTE FUNCTION inventario.trg_numerar();
CREATE TRIGGER numerar BEFORE INSERT ON ordenes.orden_trabajo FOR EACH ROW EXECUTE FUNCTION inventario.trg_numerar();

-- Escribe UNA línea de kardex y actualiza el stock. Es la única función que
-- toca esas dos tablas; todo lo demás pasa por aquí.
--   signo +1 entra, -1 sale. Devuelve el costo unitario aplicado.
CREATE OR REPLACE FUNCTION inventario.aplicar_kardex(
    p_org bigint, p_producto bigint, p_bodega bigint, p_tipo text, p_signo int,
    p_cantidad numeric, p_costo numeric, p_movimiento bigint, p_documento text)
RETURNS numeric LANGUAGE plpgsql AS $$
DECLARE
    v_saldo numeric; v_valor numeric; v_costo numeric; v_nuevo_saldo numeric;
    v_producto text; v_bodega text; v_conteo bigint;
BEGIN
    IF p_cantidad <= 0 THEN RAISE EXCEPTION 'La cantidad debe ser mayor que cero'; END IF;

    -- la bodega no puede estar en conteo
    SELECT c.conteo_id INTO v_conteo FROM inventario.conteo c
     WHERE c.bodega_id = p_bodega AND c.estado IN ('abierto','contado') LIMIT 1;
    IF v_conteo IS NOT NULL AND p_tipo <> 'ajuste' THEN
        SELECT nombre INTO v_bodega FROM inventario.bodega WHERE bodega_id = p_bodega;
        RAISE EXCEPTION 'La bodega % está en conteo físico; no admite movimientos hasta que se apruebe', v_bodega;
    END IF;

    -- bloquea la fila de stock (la crea si no existe) para que dos operaciones no descuenten a la vez
    INSERT INTO inventario.stock(org_id, producto_id, bodega_id, cantidad)
    VALUES (p_org, p_producto, p_bodega, 0) ON CONFLICT (producto_id, bodega_id) DO NOTHING;
    SELECT cantidad INTO v_saldo FROM inventario.stock
     WHERE producto_id = p_producto AND bodega_id = p_bodega FOR UPDATE;

    -- valor actual del saldo en esa bodega (último kardex)
    SELECT saldo_valor INTO v_valor FROM inventario.kardex
     WHERE producto_id = p_producto AND bodega_id = p_bodega ORDER BY kardex_id DESC LIMIT 1;
    v_valor := coalesce(v_valor, 0);

    IF p_signo = -1 THEN
        IF v_saldo < p_cantidad THEN
            SELECT p.codigo || ' ' || p.nombre, b.nombre INTO v_producto, v_bodega
              FROM inventario.producto p, inventario.bodega b WHERE p.producto_id = p_producto AND b.bodega_id = p_bodega;
            RAISE EXCEPTION 'Stock insuficiente en %: disponible % · pedido % de %', v_bodega, v_saldo, p_cantidad, v_producto
                USING ERRCODE = 'check_violation', CONSTRAINT = 'ck_stock_no_negativo';
        END IF;
        -- las salidas van al costo promedio de esa bodega
        v_costo := CASE WHEN v_saldo > 0 THEN round(v_valor / v_saldo, 6) ELSE coalesce(p_costo, 0) END;
        v_nuevo_saldo := v_saldo - p_cantidad;
        v_valor := CASE WHEN v_nuevo_saldo = 0 THEN 0 ELSE v_valor - v_costo * p_cantidad END;
    ELSE
        v_costo := coalesce(p_costo, (SELECT costo_promedio FROM inventario.producto WHERE producto_id = p_producto));
        v_nuevo_saldo := v_saldo + p_cantidad;
        v_valor := v_valor + v_costo * p_cantidad;
    END IF;

    INSERT INTO inventario.kardex(org_id, producto_id, bodega_id, tipo, signo, cantidad, costo_unitario,
                                  saldo_cantidad, saldo_valor, movimiento_id, documento)
    VALUES (p_org, p_producto, p_bodega, p_tipo, p_signo::smallint, p_cantidad, v_costo, v_nuevo_saldo, round(v_valor, 4), p_movimiento, p_documento);

    UPDATE inventario.stock SET cantidad = v_nuevo_saldo, actualizado_en = now()
     WHERE producto_id = p_producto AND bodega_id = p_bodega;

    -- costo promedio del producto en toda la organización (entradas con costo)
    IF p_signo = 1 AND p_tipo IN ('inventario_inicial','ingreso','ajuste') THEN
        UPDATE inventario.producto p SET
            costo_promedio = coalesce((SELECT round(sum(k.saldo_valor) / nullif(sum(k.saldo_cantidad), 0), 6)
                                         FROM (SELECT DISTINCT ON (bodega_id) saldo_cantidad, saldo_valor
                                                 FROM inventario.kardex WHERE producto_id = p_producto
                                                ORDER BY bodega_id, kardex_id DESC) k), p.costo_promedio),
            precio_costo_ult = CASE WHEN p_tipo = 'ingreso' THEN v_costo ELSE p.precio_costo_ult END
        WHERE p.producto_id = p_producto;
    END IF;
    RETURN v_costo;
END;
$$;

-- Aplica todas las líneas de un movimiento. Sentido: 'normal' o 'reverso' (para anular).
CREATE OR REPLACE FUNCTION inventario.aplicar_movimiento(p_id bigint, p_reverso boolean DEFAULT false)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE m record; d record; v_costo numeric; v_doc text; v_pendiente numeric;
BEGIN
    SELECT * INTO m FROM inventario.movimiento WHERE movimiento_id = p_id FOR UPDATE;
    v_doc := m.numero || CASE WHEN p_reverso THEN ' (anulación)' ELSE '' END;
    PERFORM 1 FROM inventario.movimiento_detalle WHERE movimiento_id = p_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'El movimiento % no tiene líneas', m.numero; END IF;

    FOR d IN SELECT md.*, p.tipo AS producto_tipo, p.codigo || ' ' || p.nombre AS producto
               FROM inventario.movimiento_detalle md JOIN inventario.producto p USING (producto_id)
              WHERE md.movimiento_id = p_id ORDER BY md.detalle_id
    LOOP
        IF d.producto_tipo = 'servicio' THEN
            RAISE EXCEPTION '% es un servicio y no mueve stock', d.producto;
        END IF;
        IF m.tipo IN ('inventario_inicial','ingreso') AND m.compra_id IS NULL AND d.costo_unitario IS NULL THEN
            RAISE EXCEPTION 'La línea de % necesita costo unitario', d.producto;
        END IF;
        -- un ingreso de compra no puede pasar de lo facturado
        IF m.tipo = 'ingreso' AND m.compra_id IS NOT NULL AND NOT p_reverso THEN
            IF d.compra_detalle_id IS NULL THEN
                RAISE EXCEPTION 'La línea de % debe indicar de qué línea de la factura viene', d.producto;
            END IF;
            SELECT cd.cantidad_base - coalesce((
                       SELECT sum(x.cantidad) FROM inventario.movimiento_detalle x
                         JOIN inventario.movimiento mx ON mx.movimiento_id = x.movimiento_id
                        WHERE x.compra_detalle_id = cd.detalle_id AND mx.estado = 'confirmado' AND mx.movimiento_id <> p_id), 0)
              INTO v_pendiente
              FROM inventario.compra_detalle cd WHERE cd.detalle_id = d.compra_detalle_id AND cd.compra_id = m.compra_id;
            IF v_pendiente IS NULL THEN
                RAISE EXCEPTION 'La línea de factura % no pertenece a la compra del movimiento', d.compra_detalle_id;
            END IF;
            IF d.cantidad > v_pendiente THEN
                RAISE EXCEPTION 'De % la factura tiene % por ingresar y se intenta ingresar %', d.producto, v_pendiente, d.cantidad;
            END IF;
        END IF;

        CASE m.tipo
        WHEN 'inventario_inicial', 'ingreso' THEN
            v_costo := coalesce(d.costo_unitario, (SELECT costo_unitario_base FROM inventario.compra_detalle WHERE detalle_id = d.compra_detalle_id));
            PERFORM inventario.aplicar_kardex(m.org_id, d.producto_id, m.bodega_destino_id, m.tipo,
                CASE WHEN p_reverso THEN -1 ELSE 1 END, d.cantidad, v_costo, p_id, v_doc);
        WHEN 'egreso', 'orden_trabajo', 'venta' THEN
            v_costo := inventario.aplicar_kardex(m.org_id, d.producto_id, m.bodega_origen_id, m.tipo,
                CASE WHEN p_reverso THEN 1 ELSE -1 END, d.cantidad, d.costo_unitario, p_id, v_doc);
            IF NOT p_reverso THEN
                UPDATE inventario.movimiento_detalle SET costo_unitario = v_costo WHERE detalle_id = d.detalle_id;
            END IF;
        WHEN 'transferencia' THEN
            IF NOT p_reverso THEN
                v_costo := inventario.aplicar_kardex(m.org_id, d.producto_id, m.bodega_origen_id, m.tipo, -1, d.cantidad, NULL::numeric, p_id, v_doc);
                PERFORM inventario.aplicar_kardex(m.org_id, d.producto_id, m.bodega_destino_id, m.tipo, 1, d.cantidad, v_costo, p_id, v_doc);
                UPDATE inventario.movimiento_detalle SET costo_unitario = v_costo WHERE detalle_id = d.detalle_id;
            ELSE
                v_costo := inventario.aplicar_kardex(m.org_id, d.producto_id, m.bodega_destino_id, m.tipo, -1, d.cantidad, NULL::numeric, p_id, v_doc);
                PERFORM inventario.aplicar_kardex(m.org_id, d.producto_id, m.bodega_origen_id, m.tipo, 1, d.cantidad, v_costo, p_id, v_doc);
            END IF;
        WHEN 'ajuste' THEN
            PERFORM inventario.aplicar_kardex(m.org_id, d.producto_id, m.bodega_destino_id, m.tipo,
                (CASE WHEN d.cantidad > 0 THEN 1 ELSE -1 END) * (CASE WHEN p_reverso THEN -1 ELSE 1 END),
                abs(d.cantidad), d.costo_unitario, p_id, v_doc);
        END CASE;
    END LOOP;
END;
$$;

-- Ciclo del movimiento.
CREATE OR REPLACE FUNCTION inventario.trg_movimiento_ciclo()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_tipo_destino text; v_responsable bigint; v_cambios text[];
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.estado <> 'borrador' THEN
            RAISE EXCEPTION 'El movimiento % ya se confirmó; se anula, no se borra', OLD.numero;
        END IF;
        RETURN OLD;
    END IF;
    IF OLD.estado = 'anulado' THEN
        RAISE EXCEPTION 'El movimiento % está anulado', OLD.numero;
    END IF;
    IF OLD.estado IN ('confirmado','por_confirmar') THEN
        SELECT coalesce(array_agg(n.key), '{}') INTO v_cambios
          FROM jsonb_each(to_jsonb(NEW)) n JOIN jsonb_each(to_jsonb(OLD)) o USING (key)
         WHERE n.value IS DISTINCT FROM o.value AND n.key NOT IN ('updated_at','observacion');
        IF NOT (v_cambios <@ ARRAY['estado','recibido_por','recibido_en']) THEN
            RAISE EXCEPTION 'El movimiento % ya se confirmó: no se puede cambiar %', OLD.numero, array_to_string(v_cambios, ', ');
        END IF;
    END IF;
    IF NEW.tipo IN ('orden_trabajo','ajuste') AND OLD.estado = 'borrador' AND NEW.estado <> 'borrador'
       AND current_setting('inventario.interno', true) IS DISTINCT FROM 'si' THEN
        RAISE EXCEPTION 'Los movimientos de tipo % los genera la base al cerrar la orden o aprobar el conteo', NEW.tipo;
    END IF;

    -- borrador -> confirmado / por_confirmar
    IF OLD.estado = 'borrador' AND NEW.estado IN ('confirmado','por_confirmar') THEN
        IF NEW.tipo = 'transferencia' THEN
            SELECT tipo, responsable_id INTO v_tipo_destino, v_responsable FROM inventario.bodega WHERE bodega_id = NEW.bodega_destino_id;
            -- a una maleta: sale del origen ahora, el técnico confirma después
            IF v_tipo_destino = 'maleta' AND NEW.estado = 'confirmado' THEN
                NEW.estado := 'por_confirmar';
            END IF;
        ELSIF NEW.estado = 'por_confirmar' THEN
            NEW.estado := 'confirmado';
        END IF;
        NEW.confirmado_por := coalesce(NEW.confirmado_por, app.usuario_actual());
        NEW.confirmado_en  := now();
        PERFORM inventario.aplicar_movimiento(NEW.movimiento_id, false);
        RETURN NEW;
    END IF;

    -- por_confirmar -> confirmado: el técnico recibe la maleta
    IF OLD.estado = 'por_confirmar' AND NEW.estado = 'confirmado' THEN
        SELECT responsable_id INTO v_responsable FROM inventario.bodega WHERE bodega_id = NEW.bodega_destino_id;
        IF app.usuario_actual() IS NOT NULL AND app.usuario_actual() <> v_responsable AND NOT app.es_plataforma() THEN
            RAISE EXCEPTION 'Solo el técnico responsable de la maleta puede confirmar que la recibió';
        END IF;
        NEW.recibido_por := coalesce(app.usuario_actual(), v_responsable);
        NEW.recibido_en  := now();
        RETURN NEW;
    END IF;

    -- anular: devuelve lo que salió
    IF NEW.estado = 'anulado' THEN
        IF OLD.tipo IN ('orden_trabajo','ajuste') AND current_setting('inventario.interno', true) IS DISTINCT FROM 'si' THEN
            RAISE EXCEPTION 'El movimiento % se anula anulando la orden de trabajo o el conteo', OLD.numero;
        END IF;
        IF OLD.estado IN ('confirmado','por_confirmar') THEN
            PERFORM inventario.aplicar_movimiento(NEW.movimiento_id, true);
        END IF;
        RETURN NEW;
    END IF;
    IF OLD.estado <> NEW.estado THEN
        RAISE EXCEPTION 'El movimiento % no puede pasar de % a %', OLD.numero, OLD.estado, NEW.estado;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER movimiento_ciclo BEFORE UPDATE OR DELETE ON inventario.movimiento
    FOR EACH ROW EXECUTE FUNCTION inventario.trg_movimiento_ciclo();

-- Después de confirmar o anular un ingreso de compra, la compra se marca recibida
-- o vuelve a pendiente. Va en AFTER: en BEFORE el movimiento aún no cuenta como confirmado.
CREATE OR REPLACE FUNCTION inventario.trg_movimiento_compra_estado()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.compra_id IS NOT NULL AND NEW.estado IS DISTINCT FROM OLD.estado THEN
        PERFORM inventario.revisar_compra_recibida(NEW.compra_id);
    END IF;
    RETURN NULL;
END;
$$;
CREATE TRIGGER movimiento_compra_estado AFTER UPDATE OF estado ON inventario.movimiento
    FOR EACH ROW EXECUTE FUNCTION inventario.trg_movimiento_compra_estado();

-- Las líneas solo se tocan en borrador.
CREATE OR REPLACE FUNCTION inventario.trg_movimiento_detalle_congelado()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_estado text; v_numero text;
BEGIN
    IF current_setting('inventario.interno', true) = 'si' THEN
        RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
    END IF;
    SELECT estado, numero INTO v_estado, v_numero FROM inventario.movimiento
     WHERE movimiento_id = CASE WHEN TG_OP = 'DELETE' THEN OLD.movimiento_id ELSE NEW.movimiento_id END;
    IF v_estado <> 'borrador' AND NOT (TG_OP = 'UPDATE' AND to_jsonb(NEW) - 'costo_unitario' = to_jsonb(OLD) - 'costo_unitario') THEN
        RAISE EXCEPTION 'El movimiento % está %: sus líneas no se pueden modificar', v_numero, v_estado;
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;
CREATE TRIGGER movimiento_detalle_congelado BEFORE INSERT OR UPDATE OR DELETE ON inventario.movimiento_detalle
    FOR EACH ROW EXECUTE FUNCTION inventario.trg_movimiento_detalle_congelado();

-- Una compra pasa a 'recibida' cuando todas sus líneas ingresaron completas.
CREATE OR REPLACE FUNCTION inventario.revisar_compra_recibida(p_compra bigint)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_completa boolean;
BEGIN
    SELECT bool_and(coalesce(ing.cant, 0) >= cd.cantidad_base) INTO v_completa
      FROM inventario.compra_detalle cd
      LEFT JOIN (SELECT x.compra_detalle_id, sum(x.cantidad) AS cant
                   FROM inventario.movimiento_detalle x JOIN inventario.movimiento m ON m.movimiento_id = x.movimiento_id
                  WHERE m.estado = 'confirmado' GROUP BY x.compra_detalle_id) ing ON ing.compra_detalle_id = cd.detalle_id
     WHERE cd.compra_id = p_compra;
    PERFORM set_config('inventario.interno', 'si', true);
    UPDATE inventario.compra SET estado = CASE WHEN v_completa THEN 'recibida' ELSE 'pendiente' END
     WHERE compra_id = p_compra AND estado <> 'anulada';
    PERFORM set_config('inventario.interno', '', true);
END;
$$;

-- Ciclo de la compra: la aplicación solo la anula; 'recibida' la pone la base.
CREATE OR REPLACE FUNCTION inventario.trg_compra_ciclo()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_lineas int; v_sin_producto int; v_subtotal numeric; v_iva numeric; v_ingresos int; v_cambios text[];
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.estado <> 'pendiente' OR EXISTS (SELECT 1 FROM inventario.movimiento WHERE compra_id = OLD.compra_id AND estado <> 'anulado') THEN
            RAISE EXCEPTION 'La compra % tiene ingresos o ya está cerrada; se anula, no se borra', OLD.numero_factura;
        END IF;
        RETURN OLD;
    END IF;
    IF OLD.estado = 'anulada' THEN
        RAISE EXCEPTION 'La compra % está anulada y no admite cambios', OLD.numero_factura;
    END IF;
    IF current_setting('inventario.interno', true) = 'si' THEN RETURN NEW; END IF;
    IF NEW.estado = 'recibida' AND OLD.estado <> 'recibida' THEN
        RAISE EXCEPTION 'Una compra pasa a recibida cuando sus líneas ingresan a bodega con movimientos de ingreso';
    END IF;
    IF NEW.estado = 'anulada' THEN
        SELECT count(*) INTO v_ingresos FROM inventario.movimiento WHERE compra_id = OLD.compra_id AND estado <> 'anulado';
        IF v_ingresos > 0 THEN
            RAISE EXCEPTION 'La compra % tiene % ingreso(s) a bodega; anúlalos primero (si los repuestos ya se usaron, registra una devolución al proveedor por lo que queda)', OLD.numero_factura, v_ingresos;
        END IF;
        RETURN NEW;
    END IF;
    -- con ingresos confirmados, la factura ya no se edita
    IF EXISTS (SELECT 1 FROM inventario.movimiento WHERE compra_id = OLD.compra_id AND estado <> 'anulado') THEN
        SELECT coalesce(array_agg(n.key), '{}') INTO v_cambios
          FROM jsonb_each(to_jsonb(NEW)) n JOIN jsonb_each(to_jsonb(OLD)) o USING (key)
         WHERE n.value IS DISTINCT FROM o.value AND n.key NOT IN ('updated_at','estado');
        IF array_length(v_cambios, 1) > 0 THEN
            RAISE EXCEPTION 'La compra % ya tiene ingresos a bodega: no se puede cambiar %', OLD.numero_factura, array_to_string(v_cambios, ', ');
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER compra_ciclo BEFORE UPDATE OR DELETE ON inventario.compra
    FOR EACH ROW EXECUTE FUNCTION inventario.trg_compra_ciclo();

-- Líneas de compra: congeladas desde el primer ingreso; validadas contra la cabecera al ingresar.
CREATE OR REPLACE FUNCTION inventario.trg_compra_detalle_congelado()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_compra bigint; v_estado text; v_numero text;
BEGIN
    v_compra := CASE WHEN TG_OP = 'DELETE' THEN OLD.compra_id ELSE NEW.compra_id END;
    SELECT estado, numero_factura INTO v_estado, v_numero FROM inventario.compra WHERE compra_id = v_compra;
    IF v_estado = 'anulada' OR EXISTS (SELECT 1 FROM inventario.movimiento WHERE compra_id = v_compra AND estado <> 'anulado') THEN
        RAISE EXCEPTION 'La compra % ya tiene ingresos o está anulada: sus líneas no se pueden modificar', v_numero;
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;
CREATE TRIGGER compra_detalle_congelado BEFORE INSERT OR UPDATE OR DELETE ON inventario.compra_detalle
    FOR EACH ROW EXECUTE FUNCTION inventario.trg_compra_detalle_congelado();

-- Al crear un ingreso desde una compra, la factura debe cuadrar y todas sus líneas tener producto.
CREATE OR REPLACE FUNCTION inventario.trg_movimiento_compra()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE c record; v_lineas int; v_sin_producto int; v_subtotal numeric; v_iva numeric;
BEGIN
    IF NEW.compra_id IS NULL THEN RETURN NEW; END IF;
    SELECT * INTO c FROM inventario.compra WHERE compra_id = NEW.compra_id;
    IF c.org_id <> NEW.org_id THEN RAISE EXCEPTION 'La compra es de otra organización'; END IF;
    IF c.estado = 'anulada' THEN RAISE EXCEPTION 'La compra % está anulada', c.numero_factura; END IF;
    SELECT count(*), count(*) FILTER (WHERE producto_id IS NULL), coalesce(sum(total_sin_impuesto), 0), coalesce(sum(valor_iva), 0)
      INTO v_lineas, v_sin_producto, v_subtotal, v_iva
      FROM inventario.compra_detalle WHERE compra_id = c.compra_id;
    IF v_lineas = 0 THEN RAISE EXCEPTION 'La compra % no tiene líneas', c.numero_factura; END IF;
    IF v_sin_producto > 0 THEN RAISE EXCEPTION 'La compra % tiene % línea(s) sin producto asignado', c.numero_factura, v_sin_producto; END IF;
    IF abs(v_subtotal - c.subtotal) > 0.01 OR abs(v_iva - c.iva) > 0.01 * v_lineas THEN
        RAISE EXCEPTION 'Las líneas de la compra % suman subtotal % e IVA %, pero la factura dice % y %', c.numero_factura, v_subtotal, v_iva, c.subtotal, c.iva;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER movimiento_compra BEFORE INSERT ON inventario.movimiento
    FOR EACH ROW EXECUTE FUNCTION inventario.trg_movimiento_compra();

-- ── Conteo físico ──
CREATE OR REPLACE FUNCTION inventario.trg_conteo_ciclo()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_mov bigint; v_sin_obs int; v_sin_contar int;
BEGIN
    IF TG_OP = 'INSERT' THEN
        -- carga el stock del sistema de la bodega
        INSERT INTO inventario.conteo_detalle(conteo_id, producto_id, cantidad_sistema)
        SELECT NEW.conteo_id, s.producto_id, s.cantidad FROM inventario.stock s WHERE s.bodega_id = NEW.bodega_id;
        RETURN NEW;
    END IF;
    IF OLD.estado IN ('aprobado','rechazado') THEN
        RAISE EXCEPTION 'El conteo % ya está %', OLD.numero, OLD.estado;
    END IF;
    IF OLD.estado = 'abierto' AND NEW.estado = 'contado' THEN
        SELECT count(*) FILTER (WHERE cantidad_contada IS NULL), count(*) FILTER (WHERE diferencia <> 0 AND coalesce(observacion, '') = '')
          INTO v_sin_contar, v_sin_obs FROM inventario.conteo_detalle WHERE conteo_id = NEW.conteo_id;
        IF v_sin_contar > 0 THEN RAISE EXCEPTION 'Faltan % producto(s) por contar', v_sin_contar; END IF;
        IF v_sin_obs > 0 THEN RAISE EXCEPTION '% diferencia(s) sin observación: hay que explicar cada faltante o sobrante', v_sin_obs; END IF;
        NEW.contado_por := coalesce(NEW.contado_por, app.usuario_actual());
        NEW.contado_en := now();
        RETURN NEW;
    END IF;
    IF OLD.estado = 'contado' AND NEW.estado IN ('aprobado','rechazado') THEN
        NEW.aprobado_por := coalesce(NEW.aprobado_por, app.usuario_actual());
        NEW.aprobado_en := now();
        IF NEW.aprobado_por = OLD.contado_por THEN
            RAISE EXCEPTION 'El conteo lo debe aprobar una persona distinta de quien contó';
        END IF;
        IF NEW.estado = 'aprobado' AND EXISTS (SELECT 1 FROM inventario.conteo_detalle WHERE conteo_id = NEW.conteo_id AND diferencia <> 0) THEN
            PERFORM set_config('inventario.interno', 'si', true);
            INSERT INTO inventario.movimiento(org_id, tipo, numero, bodega_destino_id, conteo_id, observacion, creado_por)
            VALUES (NEW.org_id, 'ajuste', '', NEW.bodega_id, NEW.conteo_id, 'Ajuste por conteo ' || NEW.numero, NEW.aprobado_por)
            RETURNING movimiento_id INTO v_mov;
            INSERT INTO inventario.movimiento_detalle(movimiento_id, producto_id, cantidad, costo_unitario, observacion)
            SELECT v_mov, cd.producto_id, cd.diferencia, p.costo_promedio, cd.observacion
              FROM inventario.conteo_detalle cd JOIN inventario.producto p USING (producto_id)
             WHERE cd.conteo_id = NEW.conteo_id AND cd.diferencia <> 0;
            -- el conteo ya queda aprobado en NEW: la bodega deja de estar bloqueada para el ajuste
            UPDATE inventario.conteo SET estado = 'aprobado' WHERE conteo_id = NEW.conteo_id AND false;
            UPDATE inventario.movimiento SET estado = 'confirmado', confirmado_por = NEW.aprobado_por WHERE movimiento_id = v_mov;
            PERFORM set_config('inventario.interno', '', true);
        END IF;
        RETURN NEW;
    END IF;
    IF OLD.estado <> NEW.estado THEN
        RAISE EXCEPTION 'El conteo % no puede pasar de % a %', OLD.numero, OLD.estado, NEW.estado;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER conteo_ciclo BEFORE UPDATE ON inventario.conteo FOR EACH ROW EXECUTE FUNCTION inventario.trg_conteo_ciclo();
CREATE TRIGGER conteo_cargar AFTER INSERT ON inventario.conteo FOR EACH ROW EXECUTE FUNCTION inventario.trg_conteo_ciclo();

CREATE OR REPLACE FUNCTION inventario.trg_conteo_detalle()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_estado text;
BEGIN
    SELECT estado INTO v_estado FROM inventario.conteo WHERE conteo_id = CASE WHEN TG_OP = 'DELETE' THEN OLD.conteo_id ELSE NEW.conteo_id END;
    IF v_estado <> 'abierto' THEN RAISE EXCEPTION 'El conteo está %: ya no se edita', v_estado; END IF;
    IF TG_OP = 'UPDATE' AND NEW.cantidad_sistema <> OLD.cantidad_sistema THEN
        RAISE EXCEPTION 'La cantidad del sistema la carga la base; no se edita';
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;
CREATE TRIGGER conteo_detalle_ciclo BEFORE UPDATE OR DELETE ON inventario.conteo_detalle
    FOR EACH ROW EXECUTE FUNCTION inventario.trg_conteo_detalle();

-- ── Orden de trabajo ──
CREATE OR REPLACE FUNCTION ordenes.trg_ot_ciclo()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_mov bigint; v_tipo_maleta text; v_responsable bigint; v_veh record; v_cambios text[];
BEGIN
    IF TG_OP = 'INSERT' THEN
        SELECT tipo, responsable_id INTO v_tipo_maleta, v_responsable FROM inventario.bodega WHERE bodega_id = NEW.maleta_id;
        IF v_tipo_maleta <> 'maleta' THEN RAISE EXCEPTION 'Los repuestos de una orden salen de una maleta, no de la bodega %', v_tipo_maleta; END IF;
        IF v_responsable <> NEW.tecnico_id THEN RAISE EXCEPTION 'La maleta no es del técnico de la orden'; END IF;
        SELECT estado, deleted_at, km_actuales INTO v_veh FROM flota.vehiculo WHERE vehiculo_id = NEW.vehiculo_id;
        IF v_veh.deleted_at IS NOT NULL OR v_veh.estado = 'baja' THEN RAISE EXCEPTION 'El vehículo está dado de baja'; END IF;
        IF NEW.km_apertura < v_veh.km_actuales THEN
            RAISE EXCEPTION 'El kilometraje % es menor que el último registrado del vehículo (%)', NEW.km_apertura, v_veh.km_actuales;
        END IF;
        UPDATE flota.vehiculo SET estado = 'taller', km_actuales = NEW.km_apertura WHERE vehiculo_id = NEW.vehiculo_id;
        RETURN NEW;
    END IF;
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'La orden % no se borra; se anula', OLD.numero;
    END IF;
    IF OLD.estado = 'anulada' THEN RAISE EXCEPTION 'La orden % está anulada', OLD.numero; END IF;
    IF OLD.estado = 'cerrada' AND NEW.estado <> 'anulada' THEN
        RAISE EXCEPTION 'La orden % está cerrada; lo único posible es anularla', OLD.numero;
    END IF;

    -- cerrar: descuenta repuestos de la maleta
    IF NEW.estado = 'cerrada' AND OLD.estado <> 'cerrada' THEN
        NEW.fecha_cierre := coalesce(NEW.fecha_cierre, now());
        IF NEW.km_cierre IS NULL THEN RAISE EXCEPTION 'Para cerrar la orden hace falta el kilometraje de cierre'; END IF;
        PERFORM set_config('inventario.interno', 'si', true);
        IF EXISTS (SELECT 1 FROM ordenes.ot_detalle WHERE orden_id = NEW.orden_id AND tipo = 'producto') THEN
            INSERT INTO inventario.movimiento(org_id, tipo, numero, bodega_origen_id, orden_id, observacion, creado_por)
            VALUES (NEW.org_id, 'orden_trabajo', '', NEW.maleta_id, NEW.orden_id, 'Consumo de la orden ' || NEW.numero, NEW.tecnico_id)
            RETURNING movimiento_id INTO v_mov;
            INSERT INTO inventario.movimiento_detalle(movimiento_id, producto_id, cantidad)
            SELECT v_mov, producto_id, cantidad FROM ordenes.ot_detalle WHERE orden_id = NEW.orden_id AND tipo = 'producto';
            UPDATE inventario.movimiento SET estado = 'confirmado', confirmado_por = NEW.tecnico_id WHERE movimiento_id = v_mov;
            -- costo real de cada repuesto
            UPDATE ordenes.ot_detalle d SET costo = md.costo_unitario
              FROM inventario.movimiento_detalle md
             WHERE md.movimiento_id = v_mov AND md.producto_id = d.producto_id AND d.orden_id = NEW.orden_id;
        END IF;
        PERFORM set_config('inventario.interno', '', true);
        UPDATE flota.vehiculo SET estado = 'operativo', km_actuales = greatest(km_actuales, NEW.km_cierre) WHERE vehiculo_id = NEW.vehiculo_id;
        RETURN NEW;
    END IF;

    -- anular: devuelve repuestos a la maleta si ya salieron
    IF NEW.estado = 'anulada' THEN
        PERFORM set_config('inventario.interno', 'si', true);
        UPDATE inventario.movimiento SET estado = 'anulado' WHERE orden_id = NEW.orden_id AND estado = 'confirmado';
        PERFORM set_config('inventario.interno', '', true);
        IF OLD.estado IN ('abierta','en_proceso') THEN
            UPDATE flota.vehiculo SET estado = 'operativo' WHERE vehiculo_id = NEW.vehiculo_id AND estado = 'taller';
        END IF;
        RETURN NEW;
    END IF;
    IF NEW.vehiculo_id <> OLD.vehiculo_id OR NEW.maleta_id <> OLD.maleta_id OR NEW.tecnico_id <> OLD.tecnico_id THEN
        RAISE EXCEPTION 'No se cambia el vehículo, el técnico ni la maleta de una orden; anúlala y abre otra';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER ot_ciclo BEFORE INSERT OR UPDATE OR DELETE ON ordenes.orden_trabajo
    FOR EACH ROW EXECUTE FUNCTION ordenes.trg_ot_ciclo();

CREATE OR REPLACE FUNCTION ordenes.trg_ot_detalle_congelado()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_estado text; v_numero text;
BEGIN
    IF current_setting('inventario.interno', true) = 'si' THEN RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END; END IF;
    SELECT estado, numero INTO v_estado, v_numero FROM ordenes.orden_trabajo
     WHERE orden_id = CASE WHEN TG_OP = 'DELETE' THEN OLD.orden_id ELSE NEW.orden_id END;
    IF v_estado IN ('cerrada','anulada') THEN
        RAISE EXCEPTION 'La orden % está %: sus líneas no se pueden modificar', v_numero, v_estado;
    END IF;
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$$;
CREATE TRIGGER ot_detalle_congelado BEFORE INSERT OR UPDATE OR DELETE ON ordenes.ot_detalle
    FOR EACH ROW EXECUTE FUNCTION ordenes.trg_ot_detalle_congelado();

-- ── Vistas ──
CREATE VIEW inventario.v_historial_precios WITH (security_invoker = true) AS
SELECT c.org_id, d.producto_id, p.codigo AS producto_codigo, p.nombre AS producto, p.unidad_medida,
       c.proveedor_id, pr.nombre AS proveedor, c.compra_id, c.numero_factura, c.fecha,
       d.cantidad_base, d.costo_unitario_base,
       lag(d.costo_unitario_base) OVER mismo_proveedor AS costo_anterior_proveedor,
       round(100 * (d.costo_unitario_base / nullif(lag(d.costo_unitario_base) OVER mismo_proveedor, 0) - 1), 2) AS variacion_pct_proveedor,
       lag(d.costo_unitario_base) OVER cualquier_proveedor AS costo_anterior_general,
       round(100 * (d.costo_unitario_base / nullif(lag(d.costo_unitario_base) OVER cualquier_proveedor, 0) - 1), 2) AS variacion_pct_general
FROM inventario.compra_detalle d
JOIN inventario.compra c ON c.compra_id = d.compra_id
JOIN inventario.producto p ON p.producto_id = d.producto_id
JOIN inventario.proveedor pr ON pr.proveedor_id = c.proveedor_id
WHERE c.estado <> 'anulada' AND d.producto_id IS NOT NULL
WINDOW mismo_proveedor AS (PARTITION BY d.producto_id, c.proveedor_id ORDER BY c.fecha, c.compra_id, d.detalle_id),
       cualquier_proveedor AS (PARTITION BY d.producto_id ORDER BY c.fecha, c.compra_id, d.detalle_id);

-- Qué falta por ingresar de cada compra
CREATE VIEW inventario.v_compra_pendiente_ingreso WITH (security_invoker = true) AS
SELECT c.org_id, c.compra_id, c.numero_factura, cd.detalle_id AS compra_detalle_id, cd.producto_id,
       cd.cantidad_base AS facturado,
       coalesce(sum(md.cantidad) FILTER (WHERE m.estado = 'confirmado'), 0) AS ingresado,
       cd.cantidad_base - coalesce(sum(md.cantidad) FILTER (WHERE m.estado = 'confirmado'), 0) AS pendiente
FROM inventario.compra c
JOIN inventario.compra_detalle cd ON cd.compra_id = c.compra_id
LEFT JOIN inventario.movimiento_detalle md ON md.compra_detalle_id = cd.detalle_id
LEFT JOIN inventario.movimiento m ON m.movimiento_id = md.movimiento_id
WHERE c.estado = 'pendiente'
GROUP BY c.org_id, c.compra_id, c.numero_factura, cd.detalle_id, cd.producto_id, cd.cantidad_base;

-- Productos bajo el mínimo (stock total de la organización)
CREATE VIEW inventario.v_stock_bajo_minimo WITH (security_invoker = true) AS
SELECT p.org_id, p.producto_id, p.codigo, p.nombre, p.stock_min, coalesce(sum(s.cantidad), 0) AS stock_total
FROM inventario.producto p LEFT JOIN inventario.stock s ON s.producto_id = p.producto_id
WHERE p.activo AND p.tipo = 'inventario'
GROUP BY p.org_id, p.producto_id, p.codigo, p.nombre, p.stock_min
HAVING coalesce(sum(s.cantidad), 0) < p.stock_min;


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
                            CONSTRAINT ck_vehiculo_estado CHECK (estado IN ('operativo','taller','no_operativa','baja')),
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
-- La placa es de la moto, no de la cooperativa: única en todo el sistema.
CREATE UNIQUE INDEX uq_vehiculo_placa ON flota.vehiculo(placa) WHERE deleted_at IS NULL;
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
        IF EXISTS (SELECT 1 FROM ordenes.orden_trabajo WHERE vehiculo_id = OLD.vehiculo_id AND estado IN ('abierta','en_proceso')) THEN
            RAISE EXCEPTION 'El vehículo % tiene una orden de trabajo abierta', OLD.placa;
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER vehiculo_km BEFORE UPDATE ON flota.vehiculo FOR EACH ROW EXECUTE FUNCTION flota.trg_vehiculo_km();

-- ── Traslado entre cooperativas ───────────────────────────────────────
-- La moto tiene una identidad (vehiculo_id) y una dueña por períodos. Cada hecho (orden,
-- lectura, novedad) conserva la organización de su fecha y no se reescribe al trasladar.
-- vehiculo_org: organizaciones que HAN tenido la moto. Es el anclaje de las llaves
-- compuestas (org_id, vehiculo_id) de las tablas hijas.
CREATE TABLE flota.vehiculo_org (
    org_id      BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    vehiculo_id BIGINT NOT NULL REFERENCES flota.vehiculo(vehiculo_id),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT pk_vehiculo_org PRIMARY KEY (org_id, vehiculo_id)
);
CREATE INDEX ix_vehiculo_org_vehiculo ON flota.vehiculo_org(vehiculo_id);

-- El trámite. Se escribe solo con flota.trasladar_vehiculo().
CREATE TABLE flota.traslado_vehiculo (
    traslado_id     BIGSERIAL PRIMARY KEY,
    vehiculo_id     BIGINT NOT NULL REFERENCES flota.vehiculo(vehiculo_id),
    org_origen_id   BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    org_destino_id  BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    fecha_efectiva  DATE NOT NULL,
    km_al_traslado  INT NOT NULL CONSTRAINT ck_traslado_km CHECK (km_al_traslado >= 0),
    motivo          TEXT NOT NULL CONSTRAINT ck_traslado_motivo CHECK (btrim(motivo) <> ''),
    estado          TEXT NOT NULL DEFAULT 'ejecutado'
                         CONSTRAINT ck_traslado_estado CHECK (estado IN ('solicitado','ejecutado','anulado')),
    solicitado_por  BIGINT REFERENCES registry.usuario(usuario_id),
    ejecutado_por   BIGINT REFERENCES registry.usuario(usuario_id),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_traslado_distintas CHECK (org_origen_id <> org_destino_id)
);
CREATE INDEX ix_traslado_vehiculo ON flota.traslado_vehiculo(vehiculo_id, fecha_efectiva DESC);
CREATE INDEX ix_traslado_origen   ON flota.traslado_vehiculo(org_origen_id);
CREATE INDEX ix_traslado_destino  ON flota.traslado_vehiculo(org_destino_id);

-- Los períodos de cada dueña. desde inclusivo, hasta exclusivo (primer día que ya no es suya);
-- hasta vacío = vigente; desde = -infinity cuando se desconoce el inicio (carga histórica).
CREATE TABLE flota.vehiculo_propiedad (
    propiedad_id BIGSERIAL PRIMARY KEY,
    vehiculo_id  BIGINT NOT NULL,
    org_id       BIGINT NOT NULL,
    desde        DATE NOT NULL DEFAULT '-infinity',
    hasta        DATE,
    traslado_id  BIGINT REFERENCES flota.traslado_vehiculo(traslado_id),
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_propiedad_vehiculo_org FOREIGN KEY (org_id, vehiculo_id) REFERENCES flota.vehiculo_org (org_id, vehiculo_id),
    CONSTRAINT ck_propiedad_rango CHECK (hasta IS NULL OR hasta > desde),
    CONSTRAINT ex_propiedad_solape EXCLUDE USING gist
        (vehiculo_id WITH =, daterange(desde, hasta, '[)') WITH &&)
);
CREATE UNIQUE INDEX uq_propiedad_vigente ON flota.vehiculo_propiedad(vehiculo_id) WHERE hasta IS NULL;
CREATE INDEX ix_propiedad_org ON flota.vehiculo_propiedad(org_id, vehiculo_id);

-- vehiculo.org_id = la dueña actual. Diferida: la moto se inserta primero y su trigger crea la fila de vehiculo_org.
ALTER TABLE flota.vehiculo ADD CONSTRAINT fk_vehiculo_org_actual FOREIGN KEY (org_id, vehiculo_id)
    REFERENCES flota.vehiculo_org (org_id, vehiculo_id) DEFERRABLE INITIALLY DEFERRED;

-- Moto nueva = primer período abierto.
CREATE OR REPLACE FUNCTION flota.trg_vehiculo_propiedad_inicial()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    INSERT INTO flota.vehiculo_org(org_id, vehiculo_id) VALUES (NEW.org_id, NEW.vehiculo_id);
    INSERT INTO flota.vehiculo_propiedad(vehiculo_id, org_id) VALUES (NEW.vehiculo_id, NEW.org_id);
    RETURN NEW;
END;
$$;
CREATE TRIGGER propiedad_inicial AFTER INSERT ON flota.vehiculo
    FOR EACH ROW EXECUTE FUNCTION flota.trg_vehiculo_propiedad_inicial();

-- La cooperativa de una moto solo cambia con flota.trasladar_vehiculo().
CREATE OR REPLACE FUNCTION flota.trg_vehiculo_org_fijo()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.org_id IS DISTINCT FROM OLD.org_id AND current_setting('flota.traslado', true) IS DISTINCT FROM 'si' THEN
        RAISE EXCEPTION 'La cooperativa del vehículo % solo cambia con flota.trasladar_vehiculo()', OLD.placa;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER org_fijo BEFORE UPDATE OF org_id ON flota.vehiculo
    FOR EACH ROW EXECUTE FUNCTION flota.trg_vehiculo_org_fijo();

-- Eventos de la moto. Reemplaza lo que se anotaba en movimientos_flota_*.csv.
-- Solo se agregan; no se editan ni se borran.
CREATE TABLE flota.vehiculo_evento (
    evento_id   BIGSERIAL PRIMARY KEY,
    org_id      BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    vehiculo_id BIGINT NOT NULL,
    tipo        TEXT NOT NULL CONSTRAINT ck_vehiculo_evento_tipo CHECK (tipo IN ('baja','retiro_taller','reemplazo','traslado')),
    fecha       DATE NOT NULL,
    motivo      TEXT NOT NULL CONSTRAINT ck_vehiculo_evento_motivo CHECK (btrim(motivo) <> ''),
    fuente      TEXT NOT NULL CONSTRAINT ck_vehiculo_evento_fuente CHECK (btrim(fuente) <> ''),   -- acta, llamada, panel, sistema...
    traslado_id BIGINT REFERENCES flota.traslado_vehiculo(traslado_id),
    created_by  BIGINT REFERENCES registry.usuario(usuario_id),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT fk_vehiculo_evento_vehiculo_id_org FOREIGN KEY (org_id, vehiculo_id) REFERENCES flota.vehiculo_org (org_id, vehiculo_id)
);
CREATE INDEX ix_vehiculo_evento_veh ON flota.vehiculo_evento(vehiculo_id, fecha DESC);
CREATE INDEX ix_vehiculo_evento_traslado ON flota.vehiculo_evento(traslado_id) WHERE traslado_id IS NOT NULL;

CREATE OR REPLACE FUNCTION flota.trg_evento_inmutable()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'Los eventos de la moto no se modifican ni se borran; se agrega uno nuevo';
END;
$$;
CREATE TRIGGER inmutable BEFORE UPDATE OR DELETE ON flota.vehiculo_evento
    FOR EACH ROW EXECUTE FUNCTION flota.trg_evento_inmutable();

-- Un evento 'traslado' es el que escribe flota.trasladar_vehiculo(): lleva su traslado_id, y ningún otro tipo lo lleva.
ALTER TABLE flota.vehiculo_evento ADD CONSTRAINT ck_vehiculo_evento_traslado
    CHECK ((tipo = 'traslado') = (traslado_id IS NOT NULL));

-- La baja de una moto deja su evento 'baja' en la bitácora. El motivo es opcional: quien da la baja puede declararlo
-- con set_config('flota.motivo_baja', '...', true) en su transacción; si no, queda "Baja del vehículo".
CREATE OR REPLACE FUNCTION flota.trg_vehiculo_baja_evento() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE v_motivo text := nullif(btrim(coalesce(current_setting('flota.motivo_baja', true), '')), '');
BEGIN
    IF NEW.estado = 'baja' AND OLD.estado IS DISTINCT FROM 'baja'
       AND NOT EXISTS (SELECT 1 FROM flota.vehiculo_evento WHERE vehiculo_id = NEW.vehiculo_id AND tipo = 'baja') THEN
        INSERT INTO flota.vehiculo_evento(org_id, vehiculo_id, tipo, fecha, motivo, fuente, created_by)
        VALUES (NEW.org_id, NEW.vehiculo_id, 'baja',
                coalesce((NEW.deleted_at AT TIME ZONE 'America/Guayaquil')::date, current_date),
                coalesce(v_motivo, 'Baja del vehículo'), 'sistema', app.usuario_actual());
    END IF;
    RETURN NULL;
END;
$$;
CREATE TRIGGER baja_evento AFTER UPDATE OF estado ON flota.vehiculo
    FOR EACH ROW EXECUTE FUNCTION flota.trg_vehiculo_baja_evento();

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

-- Agencias de la cooperativa. La cooperativa es la organización (tenant): sus agencias
-- cuelgan de org_id. clientes.cliente_agencia queda para la facturación de SERLOGIN.
CREATE TABLE flota.agencia (
    agencia_id BIGSERIAL PRIMARY KEY,
    org_id     BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    nombre     TEXT NOT NULL,   -- Matriz, Manta, Bahía...
    direccion  TEXT,
    ciudad     TEXT,
    provincia  TEXT,
    lat        NUMERIC(9,6) CONSTRAINT ck_flota_agencia_lat CHECK (lat BETWEEN -90 AND 90),
    lon        NUMERIC(9,6) CONSTRAINT ck_flota_agencia_lon CHECK (lon BETWEEN -180 AND 180),
    activo     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_flota_agencia_nombre UNIQUE (org_id, nombre),
    CONSTRAINT uq_agencia_org_pk UNIQUE (org_id, agencia_id)
);
CREATE INDEX ix_flota_agencia_org ON flota.agencia(org_id);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON flota.agencia
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Solo una cooperativa cliente tiene agencias: SERLOGIN no es una cooperativa. SECURITY DEFINER: lee
-- registry.organizacion sin quedar atrapada en su RLS (el control debe ser el mismo para todos); su dueño debe
-- ser superusuario o BYPASSRLS, como app.es_plataforma().
CREATE OR REPLACE FUNCTION flota.trg_agencia_en_cooperativa() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    -- Un cambio que no toca la cooperativa (nombre, dirección, activo) no se vuelve a validar.
    IF TG_OP = 'UPDATE' AND NEW.org_id = OLD.org_id THEN
        RETURN NEW;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM registry.organizacion
                   WHERE org_id = NEW.org_id AND tipo = 'cliente' AND deleted_at IS NULL) THEN
        RAISE EXCEPTION 'Las agencias son de una cooperativa cliente: la organización % no lo es', NEW.org_id;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER agencia_en_cooperativa BEFORE INSERT OR UPDATE OF org_id ON flota.agencia
    FOR EACH ROW EXECUTE FUNCTION flota.trg_agencia_en_cooperativa();

CREATE TABLE flota.capacitacion (
    cap_id             BIGSERIAL PRIMARY KEY,
    org_id             BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    agencia_id         BIGINT REFERENCES flota.agencia(agencia_id),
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
    agencia_id         BIGINT REFERENCES flota.agencia(agencia_id),
    conductor_id       BIGINT REFERENCES flota.conductor(conductor_id),   -- opcional: una moto puede estar sin conductor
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
    agencia_id         BIGINT REFERENCES flota.agencia(agencia_id),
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
    orden_id      BIGINT REFERENCES ordenes.orden_trabajo(orden_id),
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
CREATE TRIGGER ot_registra_mantenimiento AFTER UPDATE OF estado ON ordenes.orden_trabajo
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
    vehiculo_id      BIGINT NOT NULL REFERENCES flota.vehiculo(vehiculo_id),   -- siempre ligada a una moto
    conductor_id     BIGINT REFERENCES flota.conductor(conductor_id),           -- opcional
    fecha            DATE NOT NULL DEFAULT CURRENT_DATE,
    descripcion      TEXT NOT NULL,
    urgencia         TEXT NOT NULL DEFAULT 'rutina'
                          CONSTRAINT ck_novedad_urgencia CHECK (urgencia IN ('emergencia','rutina')),
    repuesto_sug_id  BIGINT REFERENCES inventario.producto(producto_id),   -- repuesto sugerido para resolverla
    origen           TEXT CONSTRAINT ck_novedad_origen CHECK (origen IN ('acta','whatsapp','orden','manual')),
    estado           TEXT NOT NULL DEFAULT 'abierta'
                          CONSTRAINT ck_novedad_estado CHECK (estado IN ('abierta','cerrada')),
    orden_cierre_id  BIGINT REFERENCES ordenes.orden_trabajo(orden_id),
    cerrado_por      BIGINT REFERENCES registry.usuario(usuario_id),
    cerrado_en       TIMESTAMPTZ,
    created_by       BIGINT REFERENCES registry.usuario(usuario_id),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_novedad_cierre CHECK (
        (estado = 'cerrada') = (cerrado_en IS NOT NULL))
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

-- Fuentes de las dos vistas siguientes: leen la historia COMPLETA de la moto (también la de
-- cooperativas anteriores) y filtran ellas mismas por la dueña actual. Corren con los permisos
-- de su dueño (sin RLS): su dueño debe ser superusuario o BYPASSRLS.
CREATE VIEW flota.v_cambio_aceite_moto WITH (security_barrier = true) AS
SELECT me.vehiculo_id, me.mant_id, me.km_ejecucion, me.fecha
FROM flota.mantenimiento_ejecutado me
JOIN flota.regla_mantenimiento rm ON rm.regla_id = me.regla_id
JOIN flota.tipo_servicio ts ON ts.tipo_servicio_id = rm.tipo_servicio_id
JOIN flota.vehiculo v ON v.vehiculo_id = me.vehiculo_id
WHERE ts.nombre ILIKE '%aceite%' AND (v.org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));

CREATE VIEW flota.v_medicion_llanta_moto WITH (security_barrier = true) AS
SELECT ot.vehiculo_id, ot.org_id, date_trunc('day', ot.fecha_cierre)::date AS fecha,
       ot.km_cierre AS km, ot.mm_llanta_del, ot.mm_llanta_tra
FROM ordenes.orden_trabajo ot
JOIN flota.vehiculo v ON v.vehiculo_id = ot.vehiculo_id
WHERE ot.estado = 'cerrada'
  AND (ot.mm_llanta_del IS NOT NULL OR ot.mm_llanta_tra IS NOT NULL)
  AND ot.km_cierre IS NOT NULL
  AND (v.org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));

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
    SELECT DISTINCT ON (vehiculo_id) vehiculo_id, km_ejecucion, fecha
    FROM flota.v_cambio_aceite_moto
    ORDER BY vehiculo_id, fecha DESC, mant_id DESC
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
    SELECT vehiculo_id, org_id, fecha, km, mm_llanta_del, mm_llanta_tra
    FROM flota.v_medicion_llanta_moto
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
-- MÓDULO INCIDENTES
-- =====================================================================

CREATE TABLE incidentes.incidente (
    incidente_id       BIGSERIAL PRIMARY KEY,
    org_id             BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    codigo             TEXT NOT NULL,   -- vacío: INC-2026-0001
    cliente_id         BIGINT REFERENCES clientes.cliente(cliente_id),
    cliente_agencia_id BIGINT REFERENCES clientes.cliente_agencia(cliente_agencia_id),
    vehiculo_id        BIGINT REFERENCES flota.vehiculo(vehiculo_id),
    conductor_id       BIGINT REFERENCES flota.conductor(conductor_id),
    tipo               TEXT NOT NULL CONSTRAINT ck_incidente_tipo CHECK (tipo IN
                             ('robo','colision','averia','sospecha','sos','otro')),
    severidad          TEXT NOT NULL DEFAULT 'media'
                            CONSTRAINT ck_incidente_severidad CHECK (severidad IN ('baja','media','alta','critica')),
    estado             TEXT NOT NULL DEFAULT 'abierto'
                            CONSTRAINT ck_incidente_estado CHECK (estado IN ('abierto','en_gestion','cerrado','recuperado','no_recuperado')),
    lat                NUMERIC(9,6) CONSTRAINT ck_incidente_lat CHECK (lat BETWEEN -90 AND 90),
    lon                NUMERIC(9,6) CONSTRAINT ck_incidente_lon CHECK (lon BETWEEN -180 AND 180),
    descripcion        TEXT,
    detectado_en       TIMESTAMPTZ NOT NULL DEFAULT now(),
    cerrado_en         TIMESTAMPTZ,
    detectado_por      BIGINT REFERENCES registry.usuario(usuario_id),
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_incidente_codigo UNIQUE (org_id, codigo),
    -- cerrado <=> con fecha de cierre
    CONSTRAINT ck_incidente_cierre CHECK ((estado IN ('cerrado','recuperado','no_recuperado')) = (cerrado_en IS NOT NULL)),
    CONSTRAINT ck_incidente_fechas CHECK (cerrado_en IS NULL OR cerrado_en >= detectado_en)
);
CREATE INDEX ix_incidente_org_estado ON incidentes.incidente(org_id, estado);
CREATE INDEX ix_incidente_fecha      ON incidentes.incidente(detectado_en DESC);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON incidentes.incidente
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Código automático y agencia coherente con el cliente
CREATE OR REPLACE FUNCTION incidentes.trg_incidente()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_cliente bigint;
BEGIN
    IF TG_OP = 'INSERT' AND (NEW.codigo IS NULL OR NEW.codigo = '') THEN
        NEW.codigo := 'INC-' || to_char(NEW.detectado_en, 'YYYY') || '-' ||
                      lpad(comun.siguiente_numero(NEW.org_id, 'incidente:' || to_char(NEW.detectado_en, 'YYYY'))::text, 4, '0');
    END IF;
    IF NEW.cliente_agencia_id IS NOT NULL THEN
        SELECT cliente_id INTO v_cliente FROM clientes.cliente_agencia WHERE cliente_agencia_id = NEW.cliente_agencia_id;
        IF NEW.cliente_id IS NULL THEN NEW.cliente_id := v_cliente;
        ELSIF NEW.cliente_id <> v_cliente THEN RAISE EXCEPTION 'La agencia no pertenece al cliente indicado'; END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER incidente_coherencia BEFORE INSERT OR UPDATE ON incidentes.incidente
    FOR EACH ROW EXECUTE FUNCTION incidentes.trg_incidente();

CREATE TABLE incidentes.incidente_evento (
    evento_id     BIGSERIAL PRIMARY KEY,
    incidente_id  BIGINT NOT NULL REFERENCES incidentes.incidente(incidente_id) ON DELETE CASCADE,
    ts            TIMESTAMPTZ NOT NULL,
    tipo          TEXT NOT NULL,
    descripcion   TEXT NOT NULL,
    creado_por    BIGINT REFERENCES registry.usuario(usuario_id),
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_inc_evento_incidente ON incidentes.incidente_evento(incidente_id, ts);

CREATE TABLE incidentes.parte_policial (
    parte_id       BIGSERIAL PRIMARY KEY,
    incidente_id   BIGINT NOT NULL REFERENCES incidentes.incidente(incidente_id) ON DELETE CASCADE,
    numero_parte   TEXT,
    upc            TEXT,
    oficial        TEXT,
    fecha          TIMESTAMPTZ,
    observaciones  TEXT,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- El parte escaneado va en comun.archivo con entidad = 'parte_policial'.

CREATE TABLE incidentes.reporte_ecu911 (
    reporte_id      BIGSERIAL PRIMARY KEY,
    incidente_id    BIGINT NOT NULL REFERENCES incidentes.incidente(incidente_id) ON DELETE CASCADE,
    numero_reporte  TEXT,
    categoria       TEXT,
    fecha_llamada   TIMESTAMPTZ,
    observaciones   TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE incidentes.siniestro (
    siniestro_id    BIGSERIAL PRIMARY KEY,
    org_id          BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    incidente_id    BIGINT REFERENCES incidentes.incidente(incidente_id),
    vehiculo_id     BIGINT NOT NULL REFERENCES flota.vehiculo(vehiculo_id),
    aseguradora     TEXT,
    poliza          TEXT,
    fecha           DATE NOT NULL,
    monto_reclamado NUMERIC(12,2) CONSTRAINT ck_siniestro_monto CHECK (monto_reclamado >= 0),
    estado_reclamo  TEXT NOT NULL DEFAULT 'abierto'
                         CONSTRAINT ck_siniestro_estado CHECK (estado_reclamo IN ('abierto','en_proceso','pagado','rechazado','cerrado')),
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON incidentes.siniestro
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();


-- =====================================================================
-- FK diferidas (referencias cruzadas entre esquemas)
-- =====================================================================
ALTER TABLE ordenes.orden_trabajo
    ADD CONSTRAINT fk_ot_vehiculo      FOREIGN KEY (vehiculo_id)      REFERENCES flota.vehiculo(vehiculo_id),
    ADD CONSTRAINT fk_ot_tipo_servicio FOREIGN KEY (tipo_servicio_id) REFERENCES flota.tipo_servicio(tipo_servicio_id),
    ADD CONSTRAINT fk_ot_conductor     FOREIGN KEY (conductor_id)     REFERENCES flota.conductor(conductor_id);

-- =====================================================================
-- Auditoría automática en tablas sensibles
-- =====================================================================
DO $$
DECLARE t record;
BEGIN
    FOR t IN SELECT * FROM (VALUES
        ('comercial','suscripcion','suscripcion_id'), ('comercial','factura_serlogin','factura_id'), ('comercial','pago','pago_id'),
        ('clientes','cliente','cliente_id'), ('clientes','contrato','contrato_id'), ('clientes','comprobante','comprobante_id'),
        ('clientes','pago_cliente','pago_id'), ('clientes','retencion','retencion_id'),
        ('inventario','producto','producto_id'), ('inventario','bodega','bodega_id'), ('inventario','compra','compra_id'),
        ('inventario','movimiento','movimiento_id'), ('inventario','conteo','conteo_id'), ('ordenes','orden_trabajo','orden_id'),
        ('flota','vehiculo','vehiculo_id'), ('flota','conductor','conductor_id'), ('flota','asignacion_vehiculo','asignacion_id'),
        ('flota','integracion_traccar','integracion_id'), ('flota','traslado_vehiculo','traslado_id'),
        ('incidentes','incidente','incidente_id'), ('incidentes','siniestro','siniestro_id')
    ) AS v(esquema, tabla, pk)
    LOOP
        EXECUTE format('CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON %I.%I FOR EACH ROW EXECUTE FUNCTION comun.trg_auditar(%L)',
                       t.esquema, t.tabla, t.pk);
    END LOOP;
END $$;

-- =====================================================================
-- Índices de claves foráneas (PostgreSQL no los crea solo)
-- =====================================================================
DO $$
DECLARE k record; n int := 0;
BEGIN
    FOR k IN
        SELECT c.conrelid::regclass AS tabla, a.attname AS columna,
               (SELECT nspname FROM pg_namespace WHERE oid = cl.relnamespace) AS esquema, cl.relname
        FROM pg_constraint c
        JOIN pg_class cl ON cl.oid = c.conrelid
        JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
        WHERE c.contype = 'f' AND array_length(c.conkey, 1) = 1
          AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = c.conrelid AND i.indkey[0] = c.conkey[1])
    LOOP
        EXECUTE format('CREATE INDEX %I ON %s (%I)', 'ix_' || k.relname || '_' || k.columna, k.tabla, k.columna);
        n := n + 1;
    END LOOP;
    RAISE NOTICE 'índices de FK creados: %', n;
END $$;

-- =====================================================================
-- Claves foráneas compuestas (org_id, id): padre e hijo de la misma organización
-- RLS filtra lo que se ve, pero la comprobación de una FK ignora RLS: una fila
-- propia podría apuntar por id a una fila ajena. Con la FK compuesta, el motor
-- exige que el org_id del hijo coincida con el del padre. Cada FK simple se
-- reemplaza por la compuesta; el padre recibe UNIQUE (org_id, pk).
-- =====================================================================
DO $$
DECLARE r record; v_pk text; v_fk text;
BEGIN
    FOR r IN SELECT * FROM (VALUES
        -- hijo,                         columna,              padre,                        pk del padre
        ('comercial.suscripcion',          'plan_id',            NULL, NULL),  -- plan es global: se omite
        ('comercial.factura_serlogin',     'suscripcion_id',     'comercial.suscripcion',        'suscripcion_id'),
        ('comun.configuracion_alerta', 'usuario_id',         'registry.usuario',            'usuario_id'),
        ('comun.archivo',              'subido_por',         'registry.usuario',            'usuario_id'),
        ('clientes.cliente_agencia',     'cliente_id',         'clientes.cliente',           'cliente_id'),
        ('clientes.contrato',            'cliente_id',         'clientes.cliente',           'cliente_id'),
        ('clientes.comprobante',         'cliente_id',         'clientes.cliente',           'cliente_id'),
        ('clientes.comprobante',         'contrato_id',        'clientes.contrato',          'contrato_id'),
        ('inventario.bodega',            'responsable_id',     'registry.usuario',            'usuario_id'),
        ('inventario.producto',          'categoria_id',       'inventario.categoria',       'categoria_id'),
        ('inventario.producto',          'marca_id',           'inventario.marca',           'marca_id'),
        ('inventario.stock',             'producto_id',        'inventario.producto',        'producto_id'),
        ('inventario.stock',             'bodega_id',          'inventario.bodega',          'bodega_id'),
        ('inventario.kardex',            'producto_id',        'inventario.producto',        'producto_id'),
        ('inventario.kardex',            'bodega_id',          'inventario.bodega',          'bodega_id'),
        ('inventario.kardex',            'movimiento_id',      'inventario.movimiento',      'movimiento_id'),
        ('inventario.proveedor_producto','proveedor_id',       'inventario.proveedor',       'proveedor_id'),
        ('inventario.proveedor_producto','producto_id',        'inventario.producto',        'producto_id'),
        ('inventario.compra',            'proveedor_id',       'inventario.proveedor',       'proveedor_id'),
        ('inventario.compra',            'registrado_por',     'registry.usuario',            'usuario_id'),
        ('inventario.movimiento',        'bodega_origen_id',   'inventario.bodega',          'bodega_id'),
        ('inventario.movimiento',        'bodega_destino_id',  'inventario.bodega',          'bodega_id'),
        ('inventario.movimiento',        'compra_id',          'inventario.compra',          'compra_id'),
        ('inventario.movimiento',        'orden_id',           'ordenes.orden_trabajo',   'orden_id'),
        ('inventario.movimiento',        'conteo_id',          'inventario.conteo',          'conteo_id'),
        ('inventario.movimiento',        'creado_por',         'registry.usuario',            'usuario_id'),
        ('inventario.movimiento',        'confirmado_por',     'registry.usuario',            'usuario_id'),
        ('inventario.movimiento',        'recibido_por',       'registry.usuario',            'usuario_id'),
        ('inventario.conteo',            'bodega_id',          'inventario.bodega',          'bodega_id'),
        ('inventario.conteo',            'contado_por',        'registry.usuario',            'usuario_id'),
        ('inventario.conteo',            'aprobado_por',       'registry.usuario',            'usuario_id'),
        ('ordenes.orden_trabajo',     'tecnico_id',         'registry.usuario',            'usuario_id'),
        ('ordenes.orden_trabajo',     'maleta_id',          'inventario.bodega',          'bodega_id'),
        ('ordenes.orden_trabajo',     'conductor_id',       'flota.conductor',            'conductor_id'),
        ('inventario.solicitud_compra',  'solicitante_id',     'registry.usuario',            'usuario_id'),
        ('inventario.solicitud_compra',  'aprobado_por',       'registry.usuario',            'usuario_id'),
        ('inventario.solicitud_compra',  'compra_id',          'inventario.compra',          'compra_id'),
        ('flota.capacitacion',           'agencia_id',         'flota.agencia',              'agencia_id'),
        ('flota.asignacion_vehiculo',    'agencia_id',         'flota.agencia',              'agencia_id'),
        ('flota.asignacion_vehiculo',    'conductor_id',       'flota.conductor',            'conductor_id'),
        ('flota.alerta_rastreo',         'geocerca_id',        'flota.geocerca',             'geocerca_id'),
        ('flota.alerta_rastreo',         'atendida_por',       'registry.usuario',            'usuario_id'),
        ('flota.viaje',                  'conductor_id',       'flota.conductor',            'conductor_id'),
        ('flota.viaje',                  'agencia_id',         'flota.agencia',              'agencia_id'),
        ('flota.llenado_combustible',    'conductor_id',       'flota.conductor',            'conductor_id'),
        ('flota.mantenimiento_ejecutado','regla_id',           'flota.regla_mantenimiento',  'regla_id'),
        ('flota.mantenimiento_ejecutado','orden_id',           'ordenes.orden_trabajo',   'orden_id'),
        ('incidentes.incidente',         'cliente_id',         'clientes.cliente',           'cliente_id'),
        ('incidentes.incidente',         'cliente_agencia_id', 'clientes.cliente_agencia',   'cliente_agencia_id'),
        ('incidentes.incidente',         'conductor_id',       'flota.conductor',            'conductor_id'),
        ('incidentes.incidente',         'detectado_por',      'registry.usuario',            'usuario_id'),
        ('incidentes.siniestro',         'incidente_id',       'incidentes.incidente',       'incidente_id'),
        -- v3.1
        ('comun.informe',                'archivo_id',         'comun.archivo',              'archivo_id'),
        ('comun.informe',                'created_by',         'registry.usuario',            'usuario_id'),
        ('comun.cierre_mes',             'cerrado_por',        'registry.usuario',            'usuario_id'),
        ('comun.cierre_mes',             'acta_archivo_id',    'comun.archivo',              'archivo_id'),
        ('ordenes.orden_trabajo',     'acta_archivo_id',    'comun.archivo',              'archivo_id'),
        ('flota.odometro',               'reportado_por',      'registry.usuario',            'usuario_id'),
        ('flota.novedad',                'conductor_id',       'flota.conductor',            'conductor_id'),
        ('flota.novedad',                'repuesto_sug_id',    'inventario.producto',        'producto_id'),
        ('flota.novedad',                'orden_cierre_id',    'ordenes.orden_trabajo',   'orden_id'),
        ('flota.novedad',                'cerrado_por',        'registry.usuario',            'usuario_id'),
        ('flota.novedad',                'created_by',         'registry.usuario',            'usuario_id'),
        ('flota.modelo_lubricante',      'producto_id',        'inventario.producto',        'producto_id')
    ) AS v(hijo, columna, padre, pk)
    WHERE v.padre IS NOT NULL
    LOOP
        -- UNIQUE (org_id, pk) en el padre, una sola vez
        v_pk := 'uq_' || CASE WHEN r.padre = 'registry.usuario' THEN 'registry_usuario' ELSE split_part(r.padre, '.', 2) END || '_org_pk';
        IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = v_pk) THEN
            EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I UNIQUE (org_id, %I)', r.padre, v_pk, r.pk);
        END IF;
        -- quitar la FK simple (nombre automático de PostgreSQL) y poner la compuesta
        v_fk := split_part(r.hijo, '.', 2) || '_' || r.columna || '_fkey';
        EXECUTE format('ALTER TABLE %s DROP CONSTRAINT IF EXISTS %I', r.hijo, v_fk);
        EXECUTE format('ALTER TABLE %s DROP CONSTRAINT IF EXISTS %I', r.hijo, 'fk_' || split_part(r.hijo, '.', 2) || '_' || r.columna);
        EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I FOREIGN KEY (org_id, %I) REFERENCES %s (org_id, %I)',
                       r.hijo, 'fk_' || split_part(r.hijo, '.', 2) || '_' || r.columna || '_org', r.columna, r.padre, r.pk);
    END LOOP;
END $$;
-- Las FK diferidas de orden_trabajo tenían nombre propio: fk_ot_vehiculo y fk_ot_conductor ya
-- fueron reemplazadas arriba; fk_ot_tipo_servicio se queda (tipo_servicio es catálogo global).
ALTER TABLE ordenes.orden_trabajo DROP CONSTRAINT IF EXISTS fk_ot_vehiculo, DROP CONSTRAINT IF EXISTS fk_ot_conductor;
ALTER TABLE inventario.kardex     DROP CONSTRAINT IF EXISTS fk_kardex_movimiento;
ALTER TABLE inventario.movimiento DROP CONSTRAINT IF EXISTS fk_movimiento_orden, DROP CONSTRAINT IF EXISTS fk_movimiento_conteo;

-- =====================================================================
-- Flota: las llaves compuestas de la moto se anclan en vehiculo_org (3.3)
-- (org_id, vehiculo_id) no apunta a vehiculo sino a las organizaciones que tuvieron
-- la moto: así trasladarla no toca la historia de las cooperativas anteriores.
-- =====================================================================
DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['ordenes.orden_trabajo','flota.asignacion_vehiculo','flota.alerta_rastreo','flota.viaje',
                             'flota.llenado_combustible','flota.mantenimiento_ejecutado','flota.odometro','flota.novedad',
                             'incidentes.incidente','incidentes.siniestro'] LOOP
        EXECUTE format('ALTER TABLE %s DROP CONSTRAINT IF EXISTS %I', t, split_part(t, '.', 2) || '_vehiculo_id_fkey');
        EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I FOREIGN KEY (org_id, vehiculo_id) REFERENCES flota.vehiculo_org (org_id, vehiculo_id)',
                       t, 'fk_' || split_part(t, '.', 2) || '_vehiculo_id_org');
    END LOOP;
END $$;

-- Un hecho nuevo debe caer dentro de un período en que esa organización tenía la moto:
-- después del traslado, la cooperativa anterior ya no registra nada de ella. En un período
-- ya cerrado solo escribe SERLOGIN (carga o corrección histórica).
CREATE OR REPLACE FUNCTION flota.trg_en_propiedad()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_fecha date; v_per record;
BEGIN
    IF NEW.vehiculo_id IS NULL THEN RETURN NEW; END IF;
    -- IF separados y no un CASE: PL/pgSQL valida todos los campos de un CASE aunque la rama no se use
    IF TG_TABLE_NAME = 'orden_trabajo' THEN
        v_fecha := (NEW.fecha_apertura AT TIME ZONE 'America/Guayaquil')::date;
    ELSIF TG_TABLE_NAME IN ('odometro','novedad','mantenimiento_ejecutado','vehiculo_evento','siniestro') THEN
        v_fecha := NEW.fecha;
    ELSIF TG_TABLE_NAME = 'asignacion_vehiculo' THEN
        v_fecha := NEW.fecha_inicio;
    ELSIF TG_TABLE_NAME = 'llenado_combustible' THEN
        v_fecha := (NEW.fecha AT TIME ZONE 'America/Guayaquil')::date;
    ELSIF TG_TABLE_NAME = 'viaje' THEN
        v_fecha := (NEW.inicio_at AT TIME ZONE 'America/Guayaquil')::date;
    ELSIF TG_TABLE_NAME = 'alerta_rastreo' THEN
        v_fecha := (NEW.ocurrido_en AT TIME ZONE 'America/Guayaquil')::date;
    ELSIF TG_TABLE_NAME = 'incidente' THEN
        v_fecha := (NEW.detectado_en AT TIME ZONE 'America/Guayaquil')::date;
    END IF;
    IF v_fecha IS NULL THEN
        RAISE EXCEPTION 'trg_en_propiedad no conoce la fecha de la tabla %', TG_TABLE_NAME;
    END IF;
    SELECT p.hasta INTO v_per FROM flota.vehiculo_propiedad p
     WHERE p.vehiculo_id = NEW.vehiculo_id AND p.org_id = NEW.org_id
       AND v_fecha >= p.desde AND (p.hasta IS NULL OR v_fecha < p.hasta);
    IF NOT FOUND THEN
        -- si la organización nunca tuvo la moto, se deja que la llave compuesta lo rechace con su nombre
        IF EXISTS (SELECT 1 FROM flota.vehiculo_org vo WHERE vo.vehiculo_id = NEW.vehiculo_id AND vo.org_id = NEW.org_id) THEN
            RAISE EXCEPTION 'La organización % no tenía el vehículo % el %', NEW.org_id, NEW.vehiculo_id, v_fecha;
        END IF;
    ELSIF v_per.hasta IS NOT NULL AND NOT app.es_plataforma() THEN
        RAISE EXCEPTION 'El período del vehículo % en la organización % ya está cerrado: solo SERLOGIN registra hechos de una moto que ya no es suya',
            NEW.vehiculo_id, NEW.org_id;
    END IF;
    RETURN NEW;
END;
$$;
DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['ordenes.orden_trabajo','flota.asignacion_vehiculo','flota.alerta_rastreo','flota.viaje',
                             'flota.llenado_combustible','flota.mantenimiento_ejecutado','flota.odometro','flota.novedad',
                             'flota.vehiculo_evento','incidentes.incidente','incidentes.siniestro'] LOOP
        EXECUTE format('CREATE TRIGGER en_propiedad BEFORE INSERT ON %s FOR EACH ROW EXECUTE FUNCTION flota.trg_en_propiedad()', t);
    END LOOP;
END $$;
-- También al cambiar la fecha, la moto o la organización de un hecho ya guardado.
DO $$
DECLARE r record;
BEGIN
    FOR r IN SELECT * FROM (VALUES
        ('ordenes.orden_trabajo','fecha_apertura'), ('flota.asignacion_vehiculo','fecha_inicio'),
        ('flota.alerta_rastreo','ocurrido_en'), ('flota.viaje','inicio_at'),
        ('flota.llenado_combustible','fecha'), ('flota.mantenimiento_ejecutado','fecha'),
        ('flota.odometro','fecha'), ('flota.novedad','fecha'),
        ('incidentes.incidente','detectado_en'), ('incidentes.siniestro','fecha')
    ) AS v(tabla, columna)
    LOOP
        EXECUTE format($t$CREATE TRIGGER en_propiedad_upd BEFORE UPDATE ON %s FOR EACH ROW
                          WHEN (OLD.org_id IS DISTINCT FROM NEW.org_id OR OLD.vehiculo_id IS DISTINCT FROM NEW.vehiculo_id
                                OR OLD.%I IS DISTINCT FROM NEW.%I)
                          EXECUTE FUNCTION flota.trg_en_propiedad()$t$, r.tabla, r.columna, r.columna);
    END LOOP;
END $$;

-- Traslado de una moto a otra organización, en una transacción: cierra la asignación,
-- cierra y abre el período, cambia la dueña y registra el evento. Solo SERLOGIN (plataforma).
-- Devuelve el id del traslado.
CREATE OR REPLACE FUNCTION flota.trasladar_vehiculo(p_vehiculo bigint, p_org_destino bigint,
                                                    p_fecha date DEFAULT current_date, p_motivo text DEFAULT NULL)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v record; v_traslado bigint; v_desde date; v_mismo_gps boolean;
BEGIN
    IF NOT app.es_plataforma() THEN
        RAISE EXCEPTION 'Solo SERLOGIN puede trasladar vehículos entre cooperativas';
    END IF;
    IF p_motivo IS NULL OR btrim(p_motivo) = '' THEN RAISE EXCEPTION 'El traslado necesita un motivo'; END IF;
    IF p_fecha IS NULL OR p_fecha > current_date THEN RAISE EXCEPTION 'La fecha efectiva no puede ser futura'; END IF;

    SELECT * INTO v FROM flota.vehiculo WHERE vehiculo_id = p_vehiculo FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'El vehículo % no existe', p_vehiculo; END IF;
    IF v.deleted_at IS NOT NULL THEN RAISE EXCEPTION 'El vehículo % está dado de baja y no se traslada', v.placa; END IF;
    IF v.org_id = p_org_destino THEN RAISE EXCEPTION 'El vehículo % ya pertenece a esa organización', v.placa; END IF;
    -- el destino es una cooperativa cliente o SERLOGIN (devolver la moto a su stock); no otras organizaciones
    IF NOT EXISTS (SELECT 1 FROM registry.organizacion WHERE org_id = p_org_destino AND estado = 'activa'
                   AND deleted_at IS NULL AND tipo IN ('cliente','serlogin')) THEN
        RAISE EXCEPTION 'La organización destino % no existe, no está activa o no es una cooperativa ni SERLOGIN', p_org_destino;
    END IF;
    IF EXISTS (SELECT 1 FROM ordenes.orden_trabajo WHERE vehiculo_id = p_vehiculo AND estado IN ('abierta','en_proceso')) THEN
        RAISE EXCEPTION 'El vehículo % tiene una orden de trabajo abierta; ciérrela antes de trasladarlo', v.placa;
    END IF;
    IF EXISTS (SELECT 1 FROM flota.viaje WHERE vehiculo_id = p_vehiculo AND fin_at IS NULL) THEN
        RAISE EXCEPTION 'El vehículo % tiene un viaje abierto; ciérrelo antes de trasladarlo', v.placa;
    END IF;

    SELECT desde INTO v_desde FROM flota.vehiculo_propiedad WHERE vehiculo_id = p_vehiculo AND hasta IS NULL;
    IF p_fecha <= v_desde THEN
        RAISE EXCEPTION 'La fecha efectiva debe ser posterior al inicio del período actual (%)', v_desde;
    END IF;
    -- si la cooperativa de origen ya tiene hechos desde esa fecha, quedarían fuera de su período
    IF EXISTS (SELECT 1 FROM flota.odometro WHERE vehiculo_id = p_vehiculo AND org_id = v.org_id AND fecha >= p_fecha
               UNION ALL SELECT 1 FROM flota.mantenimiento_ejecutado WHERE vehiculo_id = p_vehiculo AND org_id = v.org_id AND fecha >= p_fecha
               UNION ALL SELECT 1 FROM flota.novedad WHERE vehiculo_id = p_vehiculo AND org_id = v.org_id AND fecha >= p_fecha
               UNION ALL SELECT 1 FROM ordenes.orden_trabajo WHERE vehiculo_id = p_vehiculo AND org_id = v.org_id
                          AND (fecha_apertura AT TIME ZONE 'America/Guayaquil')::date >= p_fecha) THEN
        RAISE EXCEPTION 'La cooperativa de origen ya tiene registros del vehículo % desde el %; use una fecha posterior', v.placa, p_fecha;
    END IF;

    -- el GPS solo se conserva si ambas cooperativas usan el mismo servidor Traccar
    v_mismo_gps := EXISTS (SELECT 1 FROM flota.integracion_traccar a JOIN flota.integracion_traccar b ON b.base_url = a.base_url
                           WHERE a.org_id = v.org_id AND b.org_id = p_org_destino)
                   AND NOT EXISTS (SELECT 1 FROM flota.vehiculo x WHERE x.org_id = p_org_destino AND x.traccar_device_id = v.traccar_device_id
                                   AND x.deleted_at IS NULL);

    UPDATE flota.asignacion_vehiculo SET fecha_fin = greatest(fecha_inicio, p_fecha - 1)
     WHERE vehiculo_id = p_vehiculo AND fecha_fin IS NULL;

    INSERT INTO flota.traslado_vehiculo(vehiculo_id, org_origen_id, org_destino_id, fecha_efectiva, km_al_traslado, motivo,
                                        solicitado_por, ejecutado_por)
    VALUES (p_vehiculo, v.org_id, p_org_destino, p_fecha, v.km_actuales, btrim(p_motivo), app.usuario_actual(), app.usuario_actual())
    RETURNING traslado_id INTO v_traslado;

    INSERT INTO flota.vehiculo_org(org_id, vehiculo_id) VALUES (p_org_destino, p_vehiculo) ON CONFLICT DO NOTHING;
    UPDATE flota.vehiculo_propiedad SET hasta = p_fecha WHERE vehiculo_id = p_vehiculo AND hasta IS NULL;
    INSERT INTO flota.vehiculo_propiedad(vehiculo_id, org_id, desde, traslado_id) VALUES (p_vehiculo, p_org_destino, p_fecha, v_traslado);

    PERFORM set_config('flota.traslado', 'si', true);
    UPDATE flota.vehiculo SET org_id = p_org_destino,
                              traccar_device_id = CASE WHEN v_mismo_gps THEN traccar_device_id END
     WHERE vehiculo_id = p_vehiculo;
    PERFORM set_config('flota.traslado', '', true);

    INSERT INTO flota.vehiculo_evento(org_id, vehiculo_id, tipo, fecha, motivo, fuente, traslado_id, created_by)
    VALUES (p_org_destino, p_vehiculo, 'traslado', p_fecha, btrim(p_motivo), 'sistema', v_traslado, app.usuario_actual());

    RETURN v_traslado;
END;
$$;
REVOKE ALL ON FUNCTION flota.trasladar_vehiculo(bigint, bigint, date, text) FROM PUBLIC;

-- Historial técnico que acompaña a la moto: la organización actual (y SERLOGIN) ve el
-- odómetro, los mantenimientos, las órdenes y las novedades abiertas de sus motos aunque los
-- haya generado una cooperativa anterior. Sin personas ni conductores. La vista corre con los
-- permisos de su dueño (sin RLS) y filtra ella misma: su dueño debe ser superusuario o BYPASSRLS.
CREATE OR REPLACE VIEW flota.v_historial_tecnico_vehiculo WITH (security_barrier = true) AS
SELECT v.vehiculo_id, 'odometro'::text AS origen, o.fecha, o.km, o.fuente AS detalle, o.org_id
FROM flota.odometro o JOIN flota.vehiculo v ON v.vehiculo_id = o.vehiculo_id
WHERE NOT o.incoherente AND (v.org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))
UNION ALL
SELECT v.vehiculo_id, 'mantenimiento', m.fecha, m.km_ejecucion, coalesce(s.nombre, 'mantenimiento'), m.org_id
FROM flota.mantenimiento_ejecutado m JOIN flota.vehiculo v ON v.vehiculo_id = m.vehiculo_id
LEFT JOIN flota.regla_mantenimiento r ON r.regla_id = m.regla_id
LEFT JOIN flota.tipo_servicio s ON s.tipo_servicio_id = r.tipo_servicio_id
WHERE v.org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma())
UNION ALL
SELECT v.vehiculo_id, 'orden', (ot.fecha_apertura AT TIME ZONE 'America/Guayaquil')::date,
       coalesce(ot.km_cierre, ot.km_apertura), ot.numero, ot.org_id
FROM ordenes.orden_trabajo ot JOIN flota.vehiculo v ON v.vehiculo_id = ot.vehiculo_id
WHERE ot.estado <> 'anulada' AND (v.org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))
UNION ALL
SELECT v.vehiculo_id, 'novedad_abierta', n.fecha, NULL::int, n.descripcion, n.org_id
FROM flota.novedad n JOIN flota.vehiculo v ON v.vehiculo_id = n.vehiculo_id
WHERE n.estado = 'abierta' AND (v.org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));

-- Ficha mínima de las motos que la organización tuvo y ya no son suyas: sin GPS, km ni estado.
CREATE VIEW flota.v_vehiculo_anterior WITH (security_barrier = true) AS
SELECT v.vehiculo_id, v.placa, v.tipo_vehiculo_id, v.marca, v.modelo, v.anio, p.org_id, p.desde, p.hasta
FROM flota.vehiculo_propiedad p
JOIN flota.vehiculo v ON v.vehiculo_id = p.vehiculo_id
WHERE p.hasta IS NOT NULL AND p.org_id = (SELECT app.org_actual()) AND v.org_id <> p.org_id;

-- =====================================================================
-- Bloqueo de escritura en períodos cerrados (RF-21)
-- =====================================================================

-- Función genérica; la fecha que cuenta depende de la tabla. Si alguien la engancha
-- a otra tabla sin agregar su caso, falla en vez de evaluar el mes equivocado.
CREATE OR REPLACE FUNCTION comun.trg_bloquear_periodo_cerrado()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_fecha DATE; v_mes DATE;
BEGIN
    -- IF separados y no un CASE: PL/pgSQL valida todos los campos de un CASE aunque la rama no se use
    IF TG_TABLE_NAME = 'orden_trabajo' THEN
        v_fecha := (NEW.fecha_apertura AT TIME ZONE 'America/Guayaquil')::date;
    ELSIF TG_TABLE_NAME IN ('movimiento','compra','odometro') THEN
        v_fecha := NEW.fecha;
    END IF;
    IF v_fecha IS NULL THEN
        RAISE EXCEPTION 'trg_bloquear_periodo_cerrado no conoce la fecha de la tabla %', TG_TABLE_NAME;
    END IF;
    v_mes := date_trunc('month', v_fecha)::date;
    IF EXISTS (SELECT 1 FROM comun.cierre_mes WHERE org_id = NEW.org_id AND mes = v_mes) THEN
        RAISE EXCEPTION 'El período % ya está cerrado y no acepta registros nuevos ni cambios.',
            to_char(v_mes, 'YYYY-MM');
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER bloquear_periodo_cerrado BEFORE INSERT OR UPDATE ON inventario.movimiento
    FOR EACH ROW EXECUTE FUNCTION comun.trg_bloquear_periodo_cerrado();
CREATE TRIGGER bloquear_periodo_cerrado BEFORE INSERT OR UPDATE ON ordenes.orden_trabajo
    FOR EACH ROW EXECUTE FUNCTION comun.trg_bloquear_periodo_cerrado();
CREATE TRIGGER bloquear_periodo_cerrado BEFORE INSERT OR UPDATE ON inventario.compra
    FOR EACH ROW EXECUTE FUNCTION comun.trg_bloquear_periodo_cerrado();
CREATE TRIGGER bloquear_periodo_cerrado BEFORE INSERT OR UPDATE ON flota.odometro
    FOR EACH ROW EXECUTE FUNCTION comun.trg_bloquear_periodo_cerrado();

-- =====================================================================
-- Datos de catálogo que el sistema necesita para funcionar
-- =====================================================================
INSERT INTO flota.tipo_vehiculo(codigo, nombre, categoria) VALUES
    ('moto','Motocicleta','moto'), ('auto','Automóvil','auto'), ('camioneta','Camioneta','camioneta'),
    ('camion','Camión','camion'), ('bus','Bus','bus');
INSERT INTO flota.tipo_documento(codigo, nombre, aplica_a) VALUES
    ('matricula','Matrícula','vehiculo'), ('revision_tecnica','Revisión técnica vehicular','vehiculo'),
    ('soat','SPPAT / seguro obligatorio','vehiculo'), ('seguro','Póliza de seguro','vehiculo'),
    ('cedula','Cédula','conductor'), ('licencia','Licencia de conducir','conductor'),
    ('certificado_medico','Certificado médico','conductor'), ('antecedentes','Antecedentes penales','conductor');

-- Parámetros operativos iniciales (ajustables por la Gerencia o Tecnología)
INSERT INTO comun.parametro(clave, valor, tipo_dato, descripcion) VALUES
    ('ciclo_km',   '3000', 'int',     'Kilómetros para el cambio de aceite'),
    ('ciclo_dias', '90',   'int',     'Días máximos entre cambios de aceite'),
    ('aviso_pct',  '0.80', 'numeric', 'Porcentaje del ciclo al que se emite aviso preventivo (0.80 = 80%)'),
    ('iva_pct',    '0.15', 'numeric', 'Tarifa IVA vigente (0.15 = 15%)'),
    ('mm_llanta_min', '2.0', 'numeric', 'Milímetros mínimos de llanta antes del cambio obligatorio');

-- =====================================================================
-- Notas para producción
-- 1. Row-Level Security: db/rls.sql, se carga después de este archivo.
-- 2. El backend NUNCA escribe inventario.kardex ni inventario.stock: crea
--    movimientos y los confirma; la base hace el resto. rls.sql revoca el permiso.
-- 3. Odómetro: insertar en flota.odometro (no UPDATE directo a vehiculo.km_actuales);
--    el trigger trg_odometro_km lo actualiza si la lectura es coherente.
--    Para cambio de tablero (valor retrocede intencionalmente): marcar incoherente=FALSE
--    y agregar nota explicativa; la app puede forzar el UPDATE en vehiculo.km_actuales.
-- 4. Cierre de mes: INSERT en comun.cierre_mes bloquea automáticamente toda escritura
--    retroactiva en movimiento, orden_trabajo, compra y odometro del período cerrado.
-- 5. Al cerrar una OT los repuestos salen SOLO de la maleta del técnico; si no alcanza,
--    el cierre se rechaza. Flujo obligatorio: transferir principal -> maleta (y que el
--    técnico confirme) ANTES de cerrar la orden. Decisión del responsable, 2026-10-20.
-- 6. Cuando exista rrhh.empleado: FK desde registry.usuario.empleado_id y
--    flota.conductor.empleado_id.
-- 7. Traccar es la fuente de verdad del rastreo; aquí solo enlaces y caché.
-- =====================================================================

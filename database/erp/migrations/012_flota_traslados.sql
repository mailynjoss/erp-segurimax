-- ============================================================
-- 012_flota_traslados.sql
-- Flota (24/11/2026): decisiones de las guías 06 y 07 del panel.
--   1. Estado «No operativa» en el vehículo.
--   2. Novedad siempre ligada a una moto; urgencia EMERGENCIA / RUTINA.
--   3. Agencias de la cooperativa colgando de org_id (flota.agencia).
--   4. Eventos de la moto (baja, retiro a taller, reemplazo, traslado).
--   5. Traslado entre cooperativas: la moto tiene una identidad y una dueña
--      por períodos; cada hecho conserva la cooperativa de su fecha.
--   6. Placa única en todo el sistema (es de la moto, no de la cooperativa).
-- Para bases creadas con DDL 3.2; el DDL 3.3 ya nace así.
-- ============================================================

-- ── 1. Estados de la moto ───────────────────────────────────────────────
ALTER TABLE flota.vehiculo DROP CONSTRAINT ck_vehiculo_estado;
ALTER TABLE flota.vehiculo ADD CONSTRAINT ck_vehiculo_estado
    CHECK (estado IN ('operativo','taller','no_operativa','baja'));

-- ── 2. Novedad: siempre con moto; urgencia de dos valores ───────────────
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM flota.novedad WHERE vehiculo_id IS NULL) THEN
        RAISE EXCEPTION 'Hay novedades sin vehículo; asígneles su moto antes de aplicar esta migración';
    END IF;
END $$;
ALTER TABLE flota.novedad DROP CONSTRAINT ck_novedad_urgencia;
UPDATE flota.novedad SET urgencia = CASE WHEN urgencia IN ('alta','critica') THEN 'emergencia' ELSE 'rutina' END;
ALTER TABLE flota.novedad ALTER COLUMN urgencia SET DEFAULT 'rutina';
ALTER TABLE flota.novedad ADD CONSTRAINT ck_novedad_urgencia CHECK (urgencia IN ('emergencia','rutina'));
ALTER TABLE flota.novedad ALTER COLUMN vehiculo_id SET NOT NULL;
ALTER TABLE flota.novedad DROP CONSTRAINT ck_novedad_sujeto;

-- ── 3. Agencias de la cooperativa ───────────────────────────────────────
-- La cooperativa es la organización (tenant): sus agencias cuelgan de org_id.
-- clientes.cliente_agencia sigue siendo de la facturación de SERLOGIN.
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

-- Lo que ya apuntaba a clientes.cliente_agencia pasa a flota.agencia (se copian solo las agencias en uso).
INSERT INTO flota.agencia(org_id, nombre, direccion, ciudad, provincia, lat, lon, activo)
SELECT DISTINCT ON (ca.org_id, ca.nombre) ca.org_id, ca.nombre, ca.direccion, ca.ciudad, ca.provincia, ca.lat, ca.lon, ca.activo
FROM clientes.cliente_agencia ca
WHERE ca.cliente_agencia_id IN (SELECT cliente_agencia_id FROM flota.asignacion_vehiculo WHERE cliente_agencia_id IS NOT NULL
                                UNION SELECT cliente_agencia_id FROM flota.viaje WHERE cliente_agencia_id IS NOT NULL
                                UNION SELECT cliente_agencia_id FROM flota.capacitacion WHERE cliente_agencia_id IS NOT NULL)
ORDER BY ca.org_id, ca.nombre, ca.cliente_agencia_id;

DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['asignacion_vehiculo','viaje','capacitacion'] LOOP
        EXECUTE format('ALTER TABLE flota.%I ADD COLUMN agencia_id BIGINT', t);
        EXECUTE format($q$UPDATE flota.%I x SET agencia_id = a.agencia_id
                          FROM clientes.cliente_agencia ca
                          JOIN flota.agencia a ON a.org_id = ca.org_id AND a.nombre = ca.nombre
                          WHERE x.cliente_agencia_id = ca.cliente_agencia_id$q$, t);
        EXECUTE format('ALTER TABLE flota.%I DROP COLUMN cliente_agencia_id', t);
        EXECUTE format('ALTER TABLE flota.%I ADD CONSTRAINT %I FOREIGN KEY (org_id, agencia_id) REFERENCES flota.agencia (org_id, agencia_id)',
                       t, 'fk_' || t || '_agencia_id_org');
        EXECUTE format('CREATE INDEX %I ON flota.%I (agencia_id)', 'ix_' || t || '_agencia_id', t);
    END LOOP;
END $$;

-- ── 4. Traslado entre cooperativas: tablas ──────────────────────────────
-- vehiculo_org: organizaciones que HAN tenido la moto. Es el anclaje de las llaves
-- compuestas: un hecho solo puede pertenecer a una cooperativa que tuvo la moto, y
-- trasladarla no obliga a tocar ninguna fila histórica.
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
CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON flota.traslado_vehiculo
    FOR EACH ROW EXECUTE FUNCTION comun.trg_auditar('traslado_id');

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

-- Las motos que ya existen: una sola dueña, desde siempre.
INSERT INTO flota.vehiculo_org(org_id, vehiculo_id) SELECT org_id, vehiculo_id FROM flota.vehiculo;
INSERT INTO flota.vehiculo_propiedad(vehiculo_id, org_id) SELECT vehiculo_id, org_id FROM flota.vehiculo;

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

-- ── 5. Eventos de la moto ───────────────────────────────────────────────
-- Reemplaza lo que hoy se anota en movimientos_flota_*.csv. Solo se agregan; no se editan ni se borran.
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

-- ── 6. Las llaves compuestas de la moto apuntan a vehiculo_org ──────────
-- (org_id, vehiculo_id) ya no se ancla en vehiculo: así cambiar la dueña de la moto no
-- toca la historia de las cooperativas anteriores.
DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['ordenes.orden_trabajo','flota.asignacion_vehiculo','flota.alerta_rastreo','flota.viaje',
                             'flota.llenado_combustible','flota.mantenimiento_ejecutado','flota.odometro','flota.novedad',
                             'incidentes.incidente','incidentes.siniestro'] LOOP
        EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', t, 'fk_' || split_part(t, '.', 2) || '_vehiculo_id_org');
        EXECUTE format('ALTER TABLE %s ADD CONSTRAINT %I FOREIGN KEY (org_id, vehiculo_id) REFERENCES flota.vehiculo_org (org_id, vehiculo_id)',
                       t, 'fk_' || split_part(t, '.', 2) || '_vehiculo_id_org');
    END LOOP;
END $$;
ALTER TABLE flota.vehiculo DROP CONSTRAINT uq_vehiculo_org_pk;

-- Un hecho nuevo debe caer dentro de un período en que esa cooperativa tenía la moto:
-- después del traslado, la cooperativa anterior ya no registra nada de ella.
CREATE OR REPLACE FUNCTION flota.trg_en_propiedad()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE v_fecha date;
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
    -- si la organización nunca tuvo la moto, se deja que la llave compuesta lo rechace con su nombre
    IF NOT EXISTS (SELECT 1 FROM flota.vehiculo_propiedad p
                   WHERE p.vehiculo_id = NEW.vehiculo_id AND p.org_id = NEW.org_id
                     AND v_fecha >= p.desde AND (p.hasta IS NULL OR v_fecha < p.hasta))
       AND EXISTS (SELECT 1 FROM flota.vehiculo_org vo WHERE vo.vehiculo_id = NEW.vehiculo_id AND vo.org_id = NEW.org_id) THEN
        RAISE EXCEPTION 'La organización % no tenía el vehículo % el %', NEW.org_id, NEW.vehiculo_id, v_fecha;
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

-- ── 7. Placa única en todo el sistema ───────────────────────────────────
DROP INDEX flota.uq_vehiculo_placa;
CREATE UNIQUE INDEX uq_vehiculo_placa ON flota.vehiculo(placa) WHERE deleted_at IS NULL;

-- ── 8. La función de traslado ───────────────────────────────────────────
-- Una transacción: cierra la asignación, cierra y abre el período, cambia la dueña, registra el evento.
-- Solo SERLOGIN (plataforma). Devuelve el id del traslado.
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
    IF NOT EXISTS (SELECT 1 FROM registry.organizacion WHERE org_id = p_org_destino AND estado = 'activa' AND deleted_at IS NULL) THEN
        RAISE EXCEPTION 'La organización destino % no existe o no está activa', p_org_destino;
    END IF;
    IF EXISTS (SELECT 1 FROM ordenes.orden_trabajo WHERE vehiculo_id = p_vehiculo AND estado IN ('abierta','en_proceso')) THEN
        RAISE EXCEPTION 'El vehículo % tiene una orden de trabajo abierta; ciérrela antes de trasladarlo', v.placa;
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

-- ── 9. Historial técnico que acompaña a la moto ─────────────────────────
-- La cooperativa actual (y SERLOGIN) ve el historial técnico de sus motos aunque lo haya
-- generado una cooperativa anterior: odómetro, mantenimientos y órdenes. Sin personas,
-- sin novedades, sin conductores. La vista corre con los permisos de su dueño (sin RLS) y filtra ella misma.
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
WHERE ot.estado <> 'anulada' AND (v.org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));

-- Índices de las FK simples nuevas: mismo generador y mismos nombres que el DDL completo.
DO $$
DECLARE k record;
BEGIN
    FOR k IN
        SELECT c.conrelid::regclass AS tabla, a.attname AS columna, cl.relname
        FROM pg_constraint c
        JOIN pg_class cl ON cl.oid = c.conrelid
        JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
        WHERE c.contype = 'f' AND array_length(c.conkey, 1) = 1
          AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = c.conrelid AND i.indkey[0] = c.conkey[1])
    LOOP
        EXECUTE format('CREATE INDEX %I ON %s (%I)', 'ix_' || k.relname || '_' || k.columna, k.tabla, k.columna);
    END LOOP;
END $$;

-- ── 10. Seguridad por fila (bases que ya cargaron rls.sql) ──────────────
GRANT EXECUTE ON FUNCTION flota.trasladar_vehiculo(bigint, bigint, date, text) TO serlogin_app;

DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['flota.agencia','flota.vehiculo_org','flota.vehiculo_propiedad','flota.traslado_vehiculo','flota.vehiculo_evento'] LOOP
        EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY', t);
        EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY', t);
    END LOOP;
    -- agencias y eventos: cada organización lee y escribe lo suyo
    FOREACH t IN ARRAY ARRAY['flota.agencia','flota.vehiculo_evento'] LOOP
        EXECUTE format($p$
          CREATE POLICY aislamiento_org ON %s FOR ALL
            USING      (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))
            WITH CHECK (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))
        $p$, t);
    END LOOP;
    -- propiedad: la cooperativa lee la suya; solo la plataforma (y la función de traslado) escribe
    FOREACH t IN ARRAY ARRAY['flota.vehiculo_org','flota.vehiculo_propiedad'] LOOP
        EXECUTE format($p$
          CREATE POLICY lectura_propia ON %s FOR SELECT
            USING (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))
        $p$, t);
        EXECUTE format($p$
          CREATE POLICY escritura_plataforma ON %s FOR ALL
            USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()))
        $p$, t);
    END LOOP;
END $$;
CREATE POLICY lectura_partes ON flota.traslado_vehiculo FOR SELECT
    USING (org_origen_id = (SELECT app.org_actual()) OR org_destino_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));
CREATE POLICY escritura_plataforma ON flota.traslado_vehiculo FOR ALL
    USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));
-- la cooperativa que tuvo la moto sigue viendo su ficha (solo lectura)
CREATE POLICY lectura_historica ON flota.vehiculo FOR SELECT
    USING (EXISTS (SELECT 1 FROM flota.vehiculo_org vo
                   WHERE vo.vehiculo_id = vehiculo.vehiculo_id AND vo.org_id = (SELECT app.org_actual())));

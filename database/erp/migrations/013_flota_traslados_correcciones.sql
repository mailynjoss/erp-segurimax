-- ============================================================
-- 013_flota_traslados_correcciones.sql
-- Correcciones de la auditoría del 24/11/2026 al traslado entre cooperativas (012).
--   H1  el traslado rechaza la moto con un viaje abierto (bloquearía a la cooperativa nueva).
--   H2  las novedades abiertas viajan con la moto: aparecen en el historial técnico de la dueña actual.
--   H3  el aceite y las llantas se calculan con la historia completa de la moto, no solo la
--       de la organización que consulta.
--   H4  la cooperativa anterior deja de ver la ficha (GPS, km, estado); queda una ficha mínima.
--   H5  una moto ya trasladada no admite hechos nuevos de la cooperativa anterior: en un período
--       cerrado solo escribe SERLOGIN, y el control también vale al cambiar fecha, moto u organización.
-- Para bases con la migración 012; el DDL 3.3 ya nace así.
-- ============================================================

-- ── H3. Fuentes de lectura sin RLS, filtradas por la dueña actual ───────────
-- Corren con los permisos de su dueño (sin RLS) y filtran ellas mismas: su dueño debe ser
-- superusuario o BYPASSRLS. Las dos vistas públicas siguen siendo security_invoker.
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

CREATE OR REPLACE VIEW flota.v_estado_aceite WITH (security_invoker = true) AS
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

CREATE OR REPLACE VIEW flota.v_tendencia_llantas WITH (security_invoker = true) AS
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

-- ── H2. Las novedades abiertas viajan con la moto (sin conductor) ───────────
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

-- ── H4. La cooperativa anterior no ve la ficha de la moto ───────────────────
DROP POLICY lectura_historica ON flota.vehiculo;

-- Ficha mínima de las motos que tuvo y ya no son suyas: sin GPS, km ni estado.
CREATE VIEW flota.v_vehiculo_anterior WITH (security_barrier = true) AS
SELECT v.vehiculo_id, v.placa, v.tipo_vehiculo_id, v.marca, v.modelo, v.anio, p.org_id, p.desde, p.hasta
FROM flota.vehiculo_propiedad p
JOIN flota.vehiculo v ON v.vehiculo_id = p.vehiculo_id
WHERE p.hasta IS NOT NULL AND p.org_id = (SELECT app.org_actual()) AND v.org_id <> p.org_id;

-- ── H5. Período cerrado: solo SERLOGIN; el control también en los UPDATE ────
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

-- ── H1. El traslado rechaza la moto con un viaje abierto ────────────────────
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

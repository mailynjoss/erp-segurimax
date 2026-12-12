-- ============================================================
-- 015_traslado_y_bitacora.sql
-- Ajustes del 27/11/2026 antes de construir el dominio de traslado y evento (guía de traslado).
--   B1  un evento 'traslado' lleva su traslado_id y ningún otro tipo lo lleva (no se puede falsificar a mano).
--   B2  el destino de un traslado es una cooperativa cliente o SERLOGIN (devolver la moto a su stock);
--       no otras organizaciones (Segurimax).
--   B3  la baja de una moto deja su evento 'baja' en la bitácora (trigger baja_evento). El motivo es opcional:
--       set_config('flota.motivo_baja', '...', true) en la transacción de quien da la baja.
-- Para bases con la migración 014; el DDL ya nace así.
-- ============================================================

-- ── B1 ─────────────────────────────────────────────────────────────────
ALTER TABLE flota.vehiculo_evento ADD CONSTRAINT ck_vehiculo_evento_traslado
    CHECK ((tipo = 'traslado') = (traslado_id IS NOT NULL));

-- ── B3 ─────────────────────────────────────────────────────────────────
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

-- ── B2: la función completa con el destino restringido (el resto no cambia) ──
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
-- La función conserva sus permisos: EXECUTE para serlogin_app (rls.sql) y REVOKE a PUBLIC.

-- ============================================================
-- 011_ordenes_schema.sql
-- Órdenes de trabajo como dominio propio: esquema "ordenes".
-- Mueve inventario.orden_trabajo y inventario.ot_detalle a ordenes
-- sin cambiar columnas, restricciones, índices, triggers ni datos.
-- Para bases ya creadas con DDL 3.1; el DDL 3.2 ya nace así.
-- ============================================================

CREATE SCHEMA IF NOT EXISTS ordenes;

-- Las tablas arrastran sus índices, restricciones, secuencias, triggers y políticas RLS.
-- Las claves foráneas apuntan por identificador interno, así que siguen válidas.
ALTER TABLE IF EXISTS inventario.orden_trabajo SET SCHEMA ordenes;
ALTER TABLE IF EXISTS inventario.ot_detalle    SET SCHEMA ordenes;

-- Las funciones de los triggers no se mueven solas.
ALTER FUNCTION inventario.trg_ot_ciclo()             SET SCHEMA ordenes;
ALTER FUNCTION inventario.trg_ot_detalle_congelado() SET SCHEMA ordenes;

-- PL/pgSQL guarda los nombres de tabla como texto: hay que recrear los cuerpos
-- que citaban inventario.orden_trabajo / inventario.ot_detalle.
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

-- Permisos del rol de la aplicación sobre el esquema nuevo.
GRANT USAGE ON SCHEMA ordenes TO serlogin_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES    IN SCHEMA ordenes TO serlogin_app;
GRANT USAGE, SELECT                  ON ALL SEQUENCES IN SCHEMA ordenes TO serlogin_app;
ALTER DEFAULT PRIVILEGES IN SCHEMA ordenes GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO serlogin_app;
ALTER DEFAULT PRIVILEGES IN SCHEMA ordenes GRANT USAGE, SELECT ON SEQUENCES TO serlogin_app;

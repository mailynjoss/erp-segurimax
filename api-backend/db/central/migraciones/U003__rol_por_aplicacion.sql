-- Reversa de V003: los roles dejan de pertenecer a una aplicación (vuelven a ser de la organización o globales).
-- Falla si dos roles de la misma organización, de aplicaciones distintas, se llaman igual: renómbralos antes.
ALTER TABLE central.rol_permiso
    DROP CONSTRAINT fk_rol_permiso_rol, DROP CONSTRAINT fk_rol_permiso_permiso, DROP COLUMN app_id,
    ADD CONSTRAINT rol_permiso_rol_id_fkey FOREIGN KEY (rol_id) REFERENCES central.rol(rol_id),
    ADD CONSTRAINT rol_permiso_permiso_id_fkey FOREIGN KEY (permiso_id) REFERENCES central.permiso(permiso_id);
CREATE INDEX ix_rol_permiso_permiso_id ON central.rol_permiso(permiso_id);
ALTER TABLE central.rol
    DROP CONSTRAINT uq_rol_nombre, DROP CONSTRAINT uq_rol_app_pk, DROP COLUMN app_id,
    ADD CONSTRAINT uq_rol_nombre UNIQUE NULLS NOT DISTINCT (org_id, nombre);
ALTER TABLE central.permiso DROP CONSTRAINT fk_permiso_modulo, DROP CONSTRAINT uq_permiso_app_pk, DROP COLUMN app_id;
CREATE OR REPLACE FUNCTION central.trg_permiso_contrato()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_esperado text;
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.codigo <> OLD.codigo THEN
        RAISE EXCEPTION 'El código de un permiso es un contrato con las aplicaciones y no se cambia (%)', OLD.codigo;
    END IF;
    SELECT m.codigo || ':' || a.codigo INTO v_esperado
      FROM central.accion a JOIN central.modulo m ON m.modulo_id = a.modulo_id WHERE a.accion_id = NEW.accion_id;
    IF v_esperado IS NOT NULL AND NEW.codigo <> v_esperado THEN
        RAISE EXCEPTION 'El permiso debe llamarse % (módulo:acción), no %', v_esperado, NEW.codigo;
    END IF;
    RETURN NEW;
END;
$$;

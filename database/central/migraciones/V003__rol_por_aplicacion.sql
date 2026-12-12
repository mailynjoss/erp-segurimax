-- V003 — Los roles pertenecen a una aplicación: aplicación -> rol -> permiso.
-- Cada permiso (que ya es de un módulo, y el módulo de una aplicación) lleva también su aplicación; cada rol es de una
-- aplicación y solo puede reunir permisos de esa misma aplicación: la base lo exige con claves foráneas compuestas.
-- Los roles existentes pasan a la aplicación de sus permisos; un rol sin permisos pasa a la primera aplicación registrada.
-- Si un rol reúne permisos de DOS aplicaciones la migración se detiene: hay que partirlo antes. Para verlos:
--   SELECT rp.rol_id FROM central.rol_permiso rp JOIN central.permiso p ON p.permiso_id = rp.permiso_id
--   JOIN central.modulo m ON m.modulo_id = p.modulo_id GROUP BY rp.rol_id HAVING count(DISTINCT m.app_id) > 1;
ALTER TABLE central.permiso     DISABLE TRIGGER auditar;   -- la conversión no debe llenar la auditoría
ALTER TABLE central.rol         DISABLE TRIGGER auditar;
ALTER TABLE central.rol_permiso DISABLE TRIGGER auditar;

ALTER TABLE central.permiso ADD COLUMN app_id BIGINT;
UPDATE central.permiso p SET app_id = m.app_id FROM central.modulo m WHERE m.modulo_id = p.modulo_id;
ALTER TABLE central.permiso
    ALTER COLUMN app_id SET NOT NULL,
    ADD CONSTRAINT uq_permiso_app_pk UNIQUE (app_id, permiso_id),
    ADD CONSTRAINT fk_permiso_modulo FOREIGN KEY (app_id, modulo_id) REFERENCES central.modulo(app_id, modulo_id);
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
    -- la aplicación del permiso es la de su módulo: no la pone quien lo crea
    NEW.app_id := (SELECT app_id FROM central.modulo WHERE modulo_id = NEW.modulo_id);
    RETURN NEW;
END;
$$;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM central.rol_permiso rp JOIN central.permiso p ON p.permiso_id = rp.permiso_id
               GROUP BY rp.rol_id HAVING count(DISTINCT p.app_id) > 1) THEN
        RAISE EXCEPTION 'Hay roles con permisos de más de una aplicación: parte cada uno en un rol por aplicación antes de migrar';
    END IF;
END $$;
ALTER TABLE central.rol ADD COLUMN app_id BIGINT;
UPDATE central.rol r SET app_id = coalesce(
    (SELECT min(p.app_id) FROM central.rol_permiso rp JOIN central.permiso p ON p.permiso_id = rp.permiso_id WHERE rp.rol_id = r.rol_id),
    (SELECT min(app_id) FROM central.aplicacion));
ALTER TABLE central.rol
    ALTER COLUMN app_id SET NOT NULL,
    ADD CONSTRAINT rol_app_id_fkey FOREIGN KEY (app_id) REFERENCES central.aplicacion(app_id),
    DROP CONSTRAINT uq_rol_nombre,
    ADD CONSTRAINT uq_rol_nombre UNIQUE NULLS NOT DISTINCT (org_id, app_id, nombre),
    ADD CONSTRAINT uq_rol_app_pk UNIQUE (app_id, rol_id);

ALTER TABLE central.rol_permiso ADD COLUMN app_id BIGINT;
UPDATE central.rol_permiso rp SET app_id = r.app_id FROM central.rol r WHERE r.rol_id = rp.rol_id;
ALTER TABLE central.rol_permiso
    ALTER COLUMN app_id SET NOT NULL,
    DROP CONSTRAINT rol_permiso_rol_id_fkey, DROP CONSTRAINT rol_permiso_permiso_id_fkey,
    ADD CONSTRAINT fk_rol_permiso_rol     FOREIGN KEY (app_id, rol_id)     REFERENCES central.rol(app_id, rol_id),
    ADD CONSTRAINT fk_rol_permiso_permiso FOREIGN KEY (app_id, permiso_id) REFERENCES central.permiso(app_id, permiso_id);
DROP INDEX IF EXISTS central.ix_rol_permiso_permiso_id;   -- ya no hay clave foránea de una sola columna que la necesite

ALTER TABLE central.permiso     ENABLE TRIGGER auditar;
ALTER TABLE central.rol         ENABLE TRIGGER auditar;
ALTER TABLE central.rol_permiso ENABLE TRIGGER auditar;

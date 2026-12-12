-- V008 — Endurecimiento de acceso (auditoría 2026-10-24).
--   * Una organización solo puede dar de alta como usuario a una persona que obtuvo con central.persona_asegurar en la misma
--     transacción (antes bastaba un persona_id adivinado para leer sus datos desde otra organización).
--   * Las tablas nuevas ya no nacen con permisos de lectura y escritura para central_api: se le dan con GRANT explícito.
--   * usuario_evento: la inserción directa queda cerrada por política; solo app.evento_registrar escribe.
-- Sin contexto de organización (seeds, migraciones, administración) y en la plataforma el trigger no restringe.

CREATE OR REPLACE FUNCTION central.persona_asegurar(p_tipo_documento text, p_documento text, p_nombres text, p_email citext)
RETURNS bigint LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
WITH existe AS (
    SELECT persona_id, email FROM central.persona
    WHERE tipo_documento = p_tipo_documento AND documento = p_documento AND deleted_at IS NULL
), nueva AS (
    INSERT INTO central.persona (tipo_documento, documento, nombres, email)
    SELECT p_tipo_documento, p_documento, p_nombres, p_email WHERE NOT EXISTS (SELECT 1 FROM existe)
    RETURNING persona_id
), r AS (
    SELECT CASE WHEN EXISTS (SELECT 1 FROM existe WHERE email = p_email) THEN (SELECT persona_id FROM existe)
                WHEN EXISTS (SELECT 1 FROM existe)                       THEN NULL
                ELSE (SELECT persona_id FROM nueva) END AS id
)
-- anota la persona en la transacción: es la única que trg_usuario_persona deja enlazar a una organización
SELECT CASE WHEN id IS NULL THEN NULL ELSE set_config('app.persona_asegurada', id::text, true)::bigint END FROM r
$$;

CREATE OR REPLACE FUNCTION central.trg_usuario_persona()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.persona_id = OLD.persona_id THEN RETURN NEW; END IF;
    IF app.org_actual() IS NULL OR app.es_plataforma() THEN RETURN NEW; END IF;
    IF NEW.persona_id::text IS DISTINCT FROM current_setting('app.persona_asegurada', true) THEN
        RAISE EXCEPTION 'La persona de una cuenta se obtiene con central.persona_asegurar, en la misma transacción';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER persona_asegurada BEFORE INSERT OR UPDATE OF persona_id ON central.usuario
    FOR EACH ROW EXECUTE FUNCTION central.trg_usuario_persona();

ALTER DEFAULT PRIVILEGES IN SCHEMA central, oauth REVOKE SELECT, INSERT, UPDATE, DELETE ON TABLES FROM central_api;

ALTER POLICY insercion_libre ON central.usuario_evento WITH CHECK (false);

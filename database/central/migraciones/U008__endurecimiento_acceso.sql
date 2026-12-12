-- U008 — Reversa de V008.
ALTER POLICY insercion_libre ON central.usuario_evento WITH CHECK (true);
ALTER DEFAULT PRIVILEGES IN SCHEMA central, oauth GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO central_api;
DROP TRIGGER persona_asegurada ON central.usuario;
DROP FUNCTION central.trg_usuario_persona();
CREATE OR REPLACE FUNCTION central.persona_asegurar(p_tipo_documento text, p_documento text, p_nombres text, p_email citext)
RETURNS bigint LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
WITH existe AS (
    SELECT persona_id, email FROM central.persona
    WHERE tipo_documento = p_tipo_documento AND documento = p_documento AND deleted_at IS NULL
), nueva AS (
    INSERT INTO central.persona (tipo_documento, documento, nombres, email)
    SELECT p_tipo_documento, p_documento, p_nombres, p_email WHERE NOT EXISTS (SELECT 1 FROM existe)
    RETURNING persona_id
)
SELECT CASE WHEN EXISTS (SELECT 1 FROM existe WHERE email = p_email) THEN (SELECT persona_id FROM existe)
            WHEN EXISTS (SELECT 1 FROM existe)                       THEN NULL
            ELSE (SELECT persona_id FROM nueva) END
$$;

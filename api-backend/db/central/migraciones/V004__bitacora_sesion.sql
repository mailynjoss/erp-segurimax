-- V004 — Bitácora de sesión cerrada. El tipo de evento sale de un catálogo, cada evento guarda la aplicación y la sesión, y se
-- registra solo con app.evento_registrar (la API pierde el INSERT directo, con el que cualquier organización podía falsear eventos).
-- Los eventos existentes con un tipo que no está en el catálogo pasan a «otro».
CREATE TABLE central.cat_tipo_evento (
    codigo TEXT PRIMARY KEY,
    nombre TEXT NOT NULL,
    orden  SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT TRUE
);
INSERT INTO central.cat_tipo_evento (codigo, nombre, orden) VALUES
    ('login', 'Inicio de sesión', 1), ('login_fallido', 'Intento de inicio de sesión fallido', 2), ('logout', 'Cierre de sesión', 3),
    ('renovacion', 'Renovación de la sesión', 4), ('cambio_clave', 'Cambio de contraseña', 5), ('bloqueo', 'Cuenta bloqueada', 6),
    ('desbloqueo', 'Cuenta desbloqueada', 7), ('mfa_fallido', 'Segundo factor fallido', 8), ('otro', 'Otro evento', 9);

UPDATE central.usuario_evento SET tipo = 'otro' WHERE tipo NOT IN (SELECT codigo FROM central.cat_tipo_evento);
ALTER TABLE central.usuario_evento
    ADD COLUMN app_id BIGINT REFERENCES central.aplicacion(app_id),
    ADD COLUMN sesion_id TEXT,
    ADD CONSTRAINT usuario_evento_tipo_fkey FOREIGN KEY (tipo) REFERENCES central.cat_tipo_evento(codigo);
CREATE INDEX ix_usuario_evento_tipo   ON central.usuario_evento(tipo);
CREATE INDEX ix_usuario_evento_app_id ON central.usuario_evento(app_id);

ALTER TABLE central.cat_tipo_evento ENABLE ROW LEVEL SECURITY;
ALTER TABLE central.cat_tipo_evento FORCE ROW LEVEL SECURITY;
CREATE POLICY lectura_todos ON central.cat_tipo_evento FOR SELECT USING (true);
CREATE POLICY escritura_plataforma ON central.cat_tipo_evento FOR ALL
    USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));
CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON central.cat_tipo_evento
    FOR EACH ROW EXECUTE FUNCTION central.trg_auditar('codigo');

-- Registrar un evento de sesión (inicio, cierre, intento fallido, bloqueo...). Es la ÚNICA forma de escribir en la bitácora:
-- la API no tiene INSERT directo. Una petición de una organización solo puede registrar eventos de usuarios de su organización;
-- el sistema (sin organización en el contexto, como el propio servicio de autenticación de CENTRAL) puede registrar los de cualquiera.
-- p_usuario_id vacío = intento fallido de alguien que no se pudo identificar. Devuelve el id del evento, o vacío si no se permitió.
CREATE OR REPLACE FUNCTION app.evento_registrar(p_tipo text, p_usuario_id bigint, p_app_id bigint DEFAULT NULL, p_sesion_id text DEFAULT NULL,
                                               p_ip inet DEFAULT NULL, p_user_agent text DEFAULT NULL, p_descripcion text DEFAULT NULL)
RETURNS bigint LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  INSERT INTO central.usuario_evento (usuario_id, tipo, app_id, sesion_id, ip, user_agent, descripcion)
  SELECT p_usuario_id, p_tipo, p_app_id, p_sesion_id, p_ip, p_user_agent, p_descripcion
  WHERE p_usuario_id IS NULL
     OR EXISTS (SELECT 1 FROM central.usuario u WHERE u.usuario_id = p_usuario_id
                AND (app.org_actual() IS NULL OR u.org_id = app.org_actual() OR app.es_plataforma()))
  RETURNING evento_id
$$;

REVOKE ALL ON FUNCTION app.evento_registrar(text, bigint, bigint, text, inet, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.evento_registrar(text, bigint, bigint, text, inet, text, text) TO central_api;
REVOKE INSERT ON central.usuario_evento FROM central_api;
DROP POLICY IF EXISTS insercion_libre ON central.usuario_evento;
CREATE POLICY insercion_libre ON central.usuario_evento FOR INSERT WITH CHECK (true);   -- solo el dueño de la función puede insertar

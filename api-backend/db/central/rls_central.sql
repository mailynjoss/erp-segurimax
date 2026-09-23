-- =====================================================================
-- SERLOGIN — Base CENTRAL: Row Level Security y autenticación
-- Se carga DESPUÉS de ddl_central.sql.
-- =====================================================================
-- El rol serlogin_app es del clúster (los roles no pertenecen a una base), así
-- que es el mismo que usa la base de negocio. Aquí se le dan permisos sobre
-- central y oauth, y RLS decide qué filas ve.
-- Contexto por transacción, igual que en el negocio:
--   SELECT set_config('app.org_id', '5', true), set_config('app.usuario_id', '42', true);
-- =====================================================================

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'serlogin_app') THEN
    CREATE ROLE serlogin_app LOGIN PASSWORD 'serlogin_app_local'
      NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE;
  END IF;
END $$;

GRANT USAGE ON SCHEMA central, oauth, app TO serlogin_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA central, oauth TO serlogin_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA central, oauth TO serlogin_app;
REVOKE UPDATE, DELETE ON central.audit_log, central.usuario_evento FROM serlogin_app;
ALTER DEFAULT PRIVILEGES IN SCHEMA central, oauth GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO serlogin_app;
ALTER DEFAULT PRIVILEGES IN SCHEMA central, oauth GRANT USAGE, SELECT ON SEQUENCES TO serlogin_app;


-- ── Autenticación: lo único que se consulta ANTES de conocer la organización ──
-- Con RLS activa, buscar un usuario por email sin app.org_id no devolvería nada.
-- Puede devolver varias filas: el email es único por organización, no global.
CREATE OR REPLACE FUNCTION app.login_buscar(p_email public.citext)
RETURNS TABLE (usuario_id bigint, org_id bigint, hash_password text, estado text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT u.usuario_id, u.org_id, c.hash_password, u.estado
  FROM central.usuario u
  JOIN central.credencial c ON c.usuario_id = u.usuario_id
  JOIN central.organizacion o ON o.org_id = u.org_id
  WHERE u.email = p_email
    AND u.deleted_at IS NULL
    AND u.estado = 'activo'          -- un usuario bloqueado o inactivo no entra
    AND c.activo
    AND o.estado = 'activa' AND o.deleted_at IS NULL
$$;

CREATE OR REPLACE FUNCTION app.refresh_buscar(p_cliente_id bigint, p_valor_hash text)
RETURNS TABLE (token_id bigint, usuario_id bigint, org_id bigint, expira_en timestamptz, revocado boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT r.token_id, r.usuario_id, u.org_id, r.expira_en, r.revocado
  FROM oauth.refresh_token r
  JOIN central.usuario u ON u.usuario_id = r.usuario_id
  WHERE r.cliente_id = p_cliente_id AND r.valor_hash = p_valor_hash AND u.deleted_at IS NULL
$$;

CREATE OR REPLACE FUNCTION app.cliente_oauth_buscar(p_client_id text)
RETURNS TABLE (cliente_id bigint, client_secret_hash text, grant_types text[], scopes text[], estado text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT cliente_id, client_secret_hash, grant_types, scopes, estado
  FROM oauth.credencial_cliente WHERE client_id = p_client_id
$$;

-- Lo que la base de negocio necesita replicar en registry: los ids son los mismos.
CREATE OR REPLACE FUNCTION app.replica_organizacion(p_org bigint)
RETURNS TABLE (org_id bigint, slug public.citext, nombre text, tipo text, estado text, deleted_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT org_id, slug, nombre, tipo, estado, deleted_at FROM central.organizacion WHERE org_id = p_org
$$;
CREATE OR REPLACE FUNCTION app.replica_usuario(p_usuario bigint)
RETURNS TABLE (usuario_id bigint, org_id bigint, nombres text, email public.citext, estado text, deleted_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT usuario_id, org_id, nombres, email, estado, deleted_at FROM central.usuario WHERE usuario_id = p_usuario
$$;

REVOKE ALL ON FUNCTION app.login_buscar(public.citext), app.refresh_buscar(bigint, text), app.cliente_oauth_buscar(text),
                       app.replica_organizacion(bigint), app.replica_usuario(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.org_actual(), app.usuario_actual(), app.es_plataforma(),
                          app.login_buscar(public.citext), app.refresh_buscar(bigint, text), app.cliente_oauth_buscar(text),
                          app.replica_organizacion(bigint), app.replica_usuario(bigint) TO serlogin_app;


-- ── RLS en todas las tablas ──
DO $$
DECLARE t record;
BEGIN
  FOR t IN SELECT n.nspname, c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE c.relkind = 'r' AND n.nspname IN ('central','oauth')
  LOOP
    EXECUTE format('ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY', t.nspname, t.relname);
    EXECUTE format('ALTER TABLE %I.%I FORCE ROW LEVEL SECURITY', t.nspname, t.relname);
  END LOOP;
END $$;

-- La organización: la cooperativa la LEE, solo la plataforma la ESCRIBE (si pudiera
-- editar su fila, bastaría cambiar tipo a 'serlogin' para verlo todo).
CREATE POLICY lectura_propia ON central.organizacion FOR SELECT
  USING (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));
CREATE POLICY escritura_plataforma ON central.organizacion FOR ALL
  USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));

-- Usuarios: cada organización administra los suyos.
CREATE POLICY aislamiento_org ON central.usuario FOR ALL
  USING      (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))
  WITH CHECK (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));

-- Catálogos: todos leen, solo la plataforma escribe.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['central.modulo', 'central.accion', 'central.permiso'] LOOP
    EXECUTE format('CREATE POLICY lectura_todos ON %s FOR SELECT USING (true)', t);
    EXECUTE format($p$CREATE POLICY escritura_plataforma ON %s FOR ALL
        USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()))$p$, t);
  END LOOP;
END $$;

-- Roles y parámetros: se ven los globales (org_id NULL) y los propios; se escriben solo los propios.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['central.rol', 'central.parametro_config'] LOOP
    EXECUTE format($p$CREATE POLICY lectura_global_y_propia ON %s FOR SELECT
        USING (org_id IS NULL OR org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))$p$, t);
    EXECUTE format($p$CREATE POLICY escritura_propia ON %s FOR ALL
        USING      (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))
        WITH CHECK (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))$p$, t);
  END LOOP;
END $$;

CREATE POLICY lectura ON central.rol_permiso FOR SELECT
  USING (EXISTS (SELECT 1 FROM central.rol r WHERE r.rol_id = rol_permiso.rol_id));
CREATE POLICY escritura_propia ON central.rol_permiso FOR ALL
  USING (EXISTS (SELECT 1 FROM central.rol r WHERE r.rol_id = rol_permiso.rol_id
                 AND (r.org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))))
  WITH CHECK (EXISTS (SELECT 1 FROM central.rol r WHERE r.rol_id = rol_permiso.rol_id
                 AND (r.org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))));

CREATE POLICY aislamiento_org ON central.usuario_rol FOR ALL
  USING (EXISTS (SELECT 1 FROM central.usuario u WHERE u.usuario_id = usuario_rol.usuario_id)
     AND EXISTS (SELECT 1 FROM central.rol r WHERE r.rol_id = usuario_rol.rol_id));

-- Hijas del usuario: si el usuario es visible, sus credenciales, dispositivos y tokens también.
DO $$
DECLARE h record;
BEGIN
  FOR h IN SELECT * FROM (VALUES
    ('central', 'credencial',     'usuario_id'),
    ('central', 'dispositivo',    'usuario_id'),
    ('oauth',   'refresh_token',  'usuario_id'),
    ('oauth',   'token_revocado', 'usuario_id')
  ) AS v(esquema, tabla, columna)
  LOOP
    EXECUTE format('CREATE POLICY por_padre ON %I.%I FOR ALL USING (EXISTS (SELECT 1 FROM central.usuario p WHERE p.usuario_id = %I.%I))',
                   h.esquema, h.tabla, h.tabla, h.columna);
  END LOOP;
END $$;

-- Bitácoras
CREATE POLICY lectura ON central.usuario_evento FOR SELECT
  USING (EXISTS (SELECT 1 FROM central.usuario u WHERE u.usuario_id = usuario_evento.usuario_id) OR (SELECT app.es_plataforma()));
CREATE POLICY insercion_libre ON central.usuario_evento FOR INSERT WITH CHECK (true);   -- intentos fallidos antes del login
CREATE POLICY lectura ON central.audit_log FOR SELECT
  USING (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));
CREATE POLICY insercion ON central.audit_log FOR INSERT
  WITH CHECK (org_id IS NOT DISTINCT FROM (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));

-- Aplicaciones OAuth: solo la plataforma las administra.
CREATE POLICY solo_plataforma ON oauth.credencial_cliente FOR ALL
  USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));

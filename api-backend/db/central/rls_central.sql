-- =====================================================================
-- SERLOGIN — Base CENTRAL: Row Level Security y autenticación
-- Se carga DESPUÉS de ddl_central.sql.
-- =====================================================================
-- Solo la API de CENTRAL entra a esta base, con el rol central_api. Las demás
-- aplicaciones (el ERP incluido, que usa central_api) NO leen estas tablas: hablan con
-- la API de CENTRAL o con tokens. Aquí se le dan permisos a central_api sobre central
-- y oauth, y RLS decide qué filas ve.
-- Contexto por transacción, igual que en el negocio:
--   SELECT set_config('app.org_id', '5', true), set_config('app.usuario_id', '42', true);
-- =====================================================================

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'central_api') THEN
    -- sin contraseña en el repositorio: se pone al instalar, desde fuera (ALTER ROLE central_api PASSWORD '...')
    CREATE ROLE central_api LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE;
  END IF;
  -- nadie más se conecta a esta base: solo central_api (y los administradores del servidor)
  EXECUTE format('REVOKE CONNECT ON DATABASE %I FROM PUBLIC', current_database());
  EXECUTE format('GRANT CONNECT ON DATABASE %I TO central_api', current_database());
END $$;

GRANT USAGE ON SCHEMA central, oauth, app TO central_api;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA central, oauth TO central_api;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA central, oauth TO central_api;
REVOKE UPDATE, DELETE ON central.audit_log, central.usuario_evento FROM central_api;
REVOKE INSERT ON central.audit_log FROM central_api;   -- la auditoría la escriben solo los triggers, no la API
REVOKE INSERT ON central.usuario_evento FROM central_api;   -- los eventos de sesión se registran con app.evento_registrar
REVOKE UPDATE ON central.credencial FROM central_api;   -- la contraseña y sus contadores solo cambian con app.clave_cambiar, app.login_fallido y app.login_exitoso
REVOKE ALL ON central.credencial_historial, central.token_accion FROM central_api;
REVOKE ALL ON oauth.clave_firma FROM central_api;   -- las claves de firma solo las tocan las funciones de CENTRAL   -- solo las funciones de CENTRAL los tocan
REVOKE DELETE ON central.persona, central.usuario, central.organizacion, central.aplicacion FROM central_api;   -- baja lógica: se cambia el estado, no se borra
REVOKE DELETE ON central.credencial, central.factor_mfa, central.mfa_codigo_recuperacion, oauth.sesion FROM central_api;   -- se cierran o se desactivan, no se borran
REVOKE DELETE ON central.usuario_rol, central.rol_permiso, central.rol, central.permiso, central.aplicacion_version, central.catalogo_version FROM central_api;   -- las asignaciones se cierran con vigente_hasta; roles y permisos se desactivan; las versiones se bloquean
-- Una asignación solo se cierra: de usuario_rol y rol_permiso la API puede cambiar únicamente vigente_hasta. Así no puede
-- mover una asignación a otro usuario o rol (saltándose los triggers de separación de funciones, que solo ven altas y cierres)
-- ni reescribir quién la otorgó o desde cuándo vale.
REVOKE UPDATE ON central.usuario_rol, central.rol_permiso FROM central_api;
GRANT UPDATE (vigente_hasta) ON central.usuario_rol, central.rol_permiso TO central_api;
-- Sin permisos por defecto en tablas nuevas: se dan con GRANT explícito (V008).
ALTER DEFAULT PRIVILEGES IN SCHEMA central, oauth GRANT USAGE, SELECT ON SEQUENCES TO central_api;


-- ── Autenticación: lo único que se consulta ANTES de conocer la organización ──
-- Con RLS activa, buscar un usuario por email sin app.org_id no devolvería nada.
-- Devuelve una fila por cada organización donde la persona tiene una cuenta activa: si son varias,
-- la API pregunta a cuál quiere entrar. La contraseña es una sola por persona.
CREATE OR REPLACE FUNCTION app.login_buscar(p_email public.citext)
RETURNS TABLE (usuario_id bigint, org_id bigint, persona_id bigint, hash_password text, estado text, debe_cambiar boolean, bloqueada_hasta timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT u.usuario_id, u.org_id, p.persona_id, c.hash_password, u.estado, c.debe_cambiar,
         CASE WHEN c.bloqueada_hasta > now() THEN c.bloqueada_hasta END   -- hasta cuándo está bloqueada, si todavía lo está
  FROM central.persona p
  JOIN central.credencial c ON c.persona_id = p.persona_id
  JOIN central.usuario u    ON u.persona_id = p.persona_id
  JOIN central.organizacion o ON o.org_id = u.org_id
  WHERE p.email = p_email
    AND p.deleted_at IS NULL
    AND u.deleted_at IS NULL
    AND u.estado = 'activo'          -- una cuenta bloqueada o inactiva no entra
    AND c.activo
    AND o.estado = 'activa' AND o.deleted_at IS NULL
$$;

-- Intento de contraseña fallido: cuenta el intento y, al llegar al máximo (login_intentos_max, 5 por defecto), bloquea la contraseña
-- login_bloqueo_minutos (15 por defecto). Si ya estaba bloqueada no se alarga el bloqueo (así nadie puede dejar fuera a otra persona
-- insistiendo). Devuelve hasta cuándo está bloqueada, o vacío si no lo está. Los parámetros son los globales. La bitácora anota el evento.
CREATE OR REPLACE FUNCTION app.login_fallido(p_persona_id bigint) RETURNS timestamptz
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  WITH lim AS (
      SELECT coalesce((SELECT valor::int FROM central.parametro_config WHERE org_id IS NULL AND clave = 'login_intentos_max'), 5)     AS maximo,
             coalesce((SELECT valor::int FROM central.parametro_config WHERE org_id IS NULL AND clave = 'login_bloqueo_minutos'), 15) AS minutos
  ), base AS (
      SELECT c.credencial_id, c.bloqueada_hasta,
             CASE WHEN c.bloqueada_hasta <= now() THEN 1 ELSE c.intentos_fallidos + 1 END AS intentos   -- un bloqueo vencido empieza la cuenta de nuevo
      FROM central.credencial c WHERE c.persona_id = p_persona_id FOR UPDATE
  )
  UPDATE central.credencial c
     SET intentos_fallidos = b.intentos,
         bloqueada_hasta = CASE WHEN b.bloqueada_hasta > now() THEN b.bloqueada_hasta
                                WHEN b.intentos >= l.maximo THEN now() + make_interval(mins => l.minutos) END
    FROM base b, lim l
   WHERE c.credencial_id = b.credencial_id
  RETURNING c.bloqueada_hasta
$$;

-- Ingreso correcto: borra la cuenta de intentos fallidos y el bloqueo.
CREATE OR REPLACE FUNCTION app.login_exitoso(p_persona_id bigint) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  UPDATE central.credencial SET intentos_fallidos = 0, bloqueada_hasta = NULL
   WHERE persona_id = p_persona_id AND (intentos_fallidos <> 0 OR bloqueada_hasta IS NOT NULL)
$$;

-- Cambiar la contraseña (la nueva ya viene con su huella). En una sola operación: guarda la anterior en el historial, pone la nueva,
-- borra los intentos fallidos, cierra todas sus sesiones de inicio de sesión, revoca todos los refresh tokens de la persona y hace que las aplicaciones rechacen los access tokens
-- anteriores (tokens_validos_desde). p_forzar_cambio = TRUE la deja marcada para que la persona la cambie al entrar (una contraseña
-- temporal o de invitación). Devuelve falso si la persona no tiene contraseña.
CREATE OR REPLACE FUNCTION app.clave_cambiar(p_persona_id bigint, p_hash_nuevo text, p_forzar_cambio boolean DEFAULT FALSE) RETURNS boolean
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  WITH vieja AS (
      SELECT credencial_id, hash_password FROM central.credencial WHERE persona_id = p_persona_id FOR UPDATE
  ), hist AS (
      INSERT INTO central.credencial_historial (persona_id, hash_password) SELECT p_persona_id, hash_password FROM vieja RETURNING 1
  ), nueva AS (
      UPDATE central.credencial c SET hash_password = p_hash_nuevo, cambiada_en = now(), debe_cambiar = p_forzar_cambio,
                                      intentos_fallidos = 0, bloqueada_hasta = NULL
        FROM vieja v WHERE c.credencial_id = v.credencial_id RETURNING 1
  ), sesiones AS (
      UPDATE oauth.refresh_token SET revocado = TRUE, revocado_en = now()
       WHERE NOT revocado AND EXISTS (SELECT 1 FROM vieja)
         AND usuario_id IN (SELECT usuario_id FROM central.usuario WHERE persona_id = p_persona_id) RETURNING 1
  ), sso AS (
      UPDATE oauth.sesion SET revocada_en = now()
       WHERE persona_id = p_persona_id AND revocada_en IS NULL AND EXISTS (SELECT 1 FROM vieja) RETURNING 1
  ), enlaces AS (
      UPDATE central.token_accion SET usado_en = now()
       WHERE persona_id = p_persona_id AND tipo = 'recuperacion' AND usado_en IS NULL AND EXISTS (SELECT 1 FROM vieja) RETURNING 1
  ), corte AS (
      UPDATE central.usuario SET tokens_validos_desde = now() WHERE persona_id = p_persona_id AND EXISTS (SELECT 1 FROM vieja) RETURNING 1
  )
  SELECT EXISTS (SELECT 1 FROM nueva)
$$;

-- Las contraseñas que no se pueden repetir: la actual y las p_cantidad anteriores (clave_historial, 5 por defecto), más reciente primero.
-- La API verifica la contraseña nueva contra cada huella; la base no puede, porque no conoce la contraseña.
CREATE OR REPLACE FUNCTION app.clave_historial(p_persona_id bigint, p_cantidad int) RETURNS SETOF text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT hash_password FROM central.credencial WHERE persona_id = p_persona_id
  UNION ALL
  (SELECT hash_password FROM central.credencial_historial WHERE persona_id = p_persona_id
    ORDER BY creada_en DESC, historial_id DESC LIMIT greatest(p_cantidad, 0))
$$;

-- Crear un enlace de un solo uso para una persona (recuperar contraseña, verificar correo, invitar). Anula los anteriores del mismo
-- tipo que no se hayan usado. Devuelve el id, o vacío si la persona no existe o está dada de baja.
CREATE OR REPLACE FUNCTION app.token_accion_crear(p_persona_id bigint, p_tipo text, p_valor_hash text, p_expira_en timestamptz) RETURNS bigint
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  WITH anulados AS (
      UPDATE central.token_accion SET usado_en = now() WHERE persona_id = p_persona_id AND tipo = p_tipo AND usado_en IS NULL RETURNING 1
  )
  INSERT INTO central.token_accion (persona_id, tipo, valor_hash, expira_en, email_destino)
  SELECT p.persona_id, p_tipo, p_valor_hash, p_expira_en, p.email FROM central.persona p WHERE p.persona_id = p_persona_id AND p.deleted_at IS NULL
  RETURNING token_id
$$;

-- Usar un enlace: devuelve la persona si el valor existe, es de ese tipo, no se usó y no venció; si no, vacío. Lo gasta en el mismo
-- acto (no se puede usar dos veces). Si es de verificación de correo y el correo no cambió desde que se mandó, deja el correo verificado.
CREATE OR REPLACE FUNCTION app.token_accion_canjear(p_tipo text, p_valor_hash text) RETURNS bigint
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  WITH t AS (
      UPDATE central.token_accion SET usado_en = now()
       WHERE valor_hash = p_valor_hash AND tipo = p_tipo AND usado_en IS NULL AND expira_en > now()
      RETURNING persona_id, tipo, email_destino
  ), v AS (
      UPDATE central.persona p SET email_verificado_en = coalesce(p.email_verificado_en, now())
        FROM t WHERE t.tipo = 'verificacion_email' AND p.persona_id = t.persona_id AND p.email = t.email_destino RETURNING 1
  )
  SELECT persona_id FROM t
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
RETURNS TABLE (cliente_id bigint, app_id bigint, entorno text, confidencial boolean, client_secret_hash text, grant_types text[], scopes text[], estado text, redirect_uris text[])
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT cliente_id, app_id, entorno, confidencial, client_secret_hash, grant_types, scopes, estado, redirect_uris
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
  SELECT u.usuario_id, u.org_id, p.nombres, p.email, u.estado, u.deleted_at
  FROM central.usuario u JOIN central.persona p ON p.persona_id = u.persona_id WHERE u.usuario_id = p_usuario
$$;

-- Registrar un evento de sesión (inicio, cierre, intento fallido, bloqueo...). Es la ÚNICA forma de escribir en la bitácora:
-- la API no tiene INSERT directo. Una petición de una organización solo puede registrar eventos de usuarios de su organización;
-- el sistema (sin organización en el contexto, como el propio servicio de autenticación de CENTRAL) puede registrar los de cualquiera.
-- p_usuario_id vacío = intento fallido de alguien que no se pudo identificar. Devuelve el id del evento, o vacío si no se permitió.
CREATE OR REPLACE FUNCTION app.evento_registrar(p_tipo text, p_usuario_id bigint, p_app_id bigint DEFAULT NULL, p_sesion_id uuid DEFAULT NULL,
                                               p_ip inet DEFAULT NULL, p_user_agent text DEFAULT NULL, p_descripcion text DEFAULT NULL)
RETURNS bigint LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  INSERT INTO central.usuario_evento (usuario_id, tipo, app_id, sesion_id, ip, user_agent, descripcion)
  SELECT p_usuario_id, p_tipo, p_app_id, p_sesion_id, p_ip, p_user_agent, p_descripcion
  WHERE p_usuario_id IS NULL
     OR EXISTS (SELECT 1 FROM central.usuario u WHERE u.usuario_id = p_usuario_id
                AND (app.org_actual() IS NULL OR u.org_id = app.org_actual() OR app.es_plataforma()))
  RETURNING evento_id
$$;

-- Una sesión de inicio de sesión por su identificador (el de la cookie): devuelve la persona, cuándo pasó el segundo factor y cuándo vence, si
-- sigue abierta, no venció y la persona no está dada de baja; y anota que se usó. Si no, no devuelve nada.
CREATE OR REPLACE FUNCTION app.sesion_buscar(p_sesion_id uuid)
RETURNS TABLE (persona_id bigint, mfa_verificado_en timestamptz, expira_en timestamptz)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  UPDATE oauth.sesion s SET ultimo_uso_en = now()
    FROM central.persona p
   WHERE s.sesion_id = p_sesion_id AND s.revocada_en IS NULL AND s.expira_en > now() AND p.persona_id = s.persona_id AND p.deleted_at IS NULL
  RETURNING s.persona_id, s.mfa_verificado_en, s.expira_en
$$;

-- La clave con la que se firma ahora: su identificador, el algoritmo y la clave privada CIFRADA (la API la descifra).
CREATE OR REPLACE FUNCTION app.clave_firma_activa()
RETURNS TABLE (kid text, algoritmo text, clave_privada_cifrada text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT kid, algoritmo, clave_privada_cifrada FROM oauth.clave_firma WHERE estado = 'activa'
$$;

-- Las claves públicas que se publican (JWKS): la activa y las retiradas, para poder verificar tokens firmados antes de la rotación.
CREATE OR REPLACE FUNCTION app.clave_firma_publicas()
RETURNS TABLE (kid text, algoritmo text, clave_publica text, estado text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT kid, algoritmo, clave_publica, estado FROM oauth.clave_firma WHERE estado IN ('activa', 'retirada') ORDER BY creada_en DESC, clave_id DESC
$$;

-- Rotar la clave de firma: la activa pasa a retirada (sigue publicándose) y la nueva queda activa. Las dos sentencias van en una sola
-- llamada: o pasan las dos o no pasa ninguna. Devuelve el id de la nueva. Cuando ya no quede ningún token firmado con una retirada, se marca
-- «revocada» (UPDATE de estado) y deja de publicarse.
CREATE OR REPLACE FUNCTION app.clave_firma_rotar(p_kid text, p_algoritmo text, p_clave_publica text, p_clave_privada_cifrada text) RETURNS bigint
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  UPDATE oauth.clave_firma SET estado = 'retirada', retirada_en = now() WHERE estado = 'activa';
  INSERT INTO oauth.clave_firma (kid, algoritmo, clave_publica, clave_privada_cifrada) VALUES (p_kid, p_algoritmo, p_clave_publica, p_clave_privada_cifrada) RETURNING clave_id;
$$;

-- Qué hacer con la versión de una aplicación que alguien está usando (la comprueba la API, p. ej. al iniciar sesión desde
-- una app móvil): bloqueada, actualizar_obligatorio, actualizar_sugerido, ok o desconocida (la versión no está registrada).
-- Devuelve vacío si la aplicación no existe. Definer: la tabla de aplicaciones solo la ve la plataforma.
CREATE OR REPLACE FUNCTION app.version_evaluar(p_app_id bigint, p_mayor int, p_menor int, p_parche int)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT CASE WHEN v.version_id IS NULL     THEN 'desconocida'
              WHEN v.estado = 'bloqueada'   THEN 'bloqueada'
              WHEN m.version_id IS NOT NULL AND (v.mayor, v.menor, v.parche) < (m.mayor, m.menor, m.parche)
                   THEN CASE WHEN a.actualizacion_obligatoria THEN 'actualizar_obligatorio' ELSE 'actualizar_sugerido' END
              WHEN v.estado = 'obsoleta'    THEN 'actualizar_sugerido'
              ELSE 'ok' END
  FROM central.aplicacion a
  LEFT JOIN central.aplicacion_version v ON v.app_id = a.app_id AND (v.mayor, v.menor, v.parche) = (p_mayor, p_menor, p_parche)
  LEFT JOIN central.aplicacion_version m ON m.app_id = a.app_id AND m.version_id = a.version_minima_id
  WHERE a.app_id = p_app_id
$$;

REVOKE ALL ON FUNCTION central.persona_asegurar(text, text, text, citext) FROM PUBLIC;
REVOKE ALL ON FUNCTION app.version_evaluar(bigint, int, int, int) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.version_evaluar(bigint, int, int, int) TO central_api;
REVOKE ALL ON FUNCTION app.mfa_activa(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.mfa_activa(bigint) TO central_api;
REVOKE ALL ON FUNCTION app.sesion_buscar(uuid), app.clave_firma_activa(), app.clave_firma_publicas(), app.clave_firma_rotar(text, text, text, text),
                       app.evento_registrar(text, bigint, bigint, uuid, inet, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.sesion_buscar(uuid), app.clave_firma_activa(), app.clave_firma_publicas(), app.clave_firma_rotar(text, text, text, text),
                          app.evento_registrar(text, bigint, bigint, uuid, inet, text, text) TO central_api;
REVOKE ALL ON FUNCTION app.login_buscar(public.citext), app.login_fallido(bigint), app.login_exitoso(bigint), app.clave_cambiar(bigint, text, boolean), app.clave_historial(bigint, int), app.token_accion_crear(bigint, text, text, timestamptz), app.token_accion_canjear(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.login_buscar(public.citext), app.login_fallido(bigint), app.login_exitoso(bigint), app.clave_cambiar(bigint, text, boolean), app.clave_historial(bigint, int), app.token_accion_crear(bigint, text, text, timestamptz), app.token_accion_canjear(text, text) TO central_api;
REVOKE ALL ON FUNCTION app.login_buscar(public.citext), app.refresh_buscar(bigint, text), app.cliente_oauth_buscar(text),
                       app.replica_organizacion(bigint), app.replica_usuario(bigint),
                       oauth.rotar_refresh(bigint, text, text, timestamptz), oauth.codigo_canjear(bigint, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION central.persona_asegurar(text, text, text, citext) TO central_api;
GRANT EXECUTE ON FUNCTION app.org_actual(), app.usuario_actual(), app.es_plataforma(),
                          app.login_buscar(public.citext), app.refresh_buscar(bigint, text), app.cliente_oauth_buscar(text),
                          app.replica_organizacion(bigint), app.replica_usuario(bigint),
                          oauth.rotar_refresh(bigint, text, text, timestamptz), oauth.codigo_canjear(bigint, text, text, text) TO central_api;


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

-- Personas: una organización ve a quienes tienen cuenta en ella; solo la plataforma las crea (las organizaciones
-- usan central.persona_asegurar) y solo la plataforma o la propia persona cambian sus datos, porque son
-- los mismos en todas sus organizaciones.
CREATE POLICY lectura ON central.persona FOR SELECT
  USING ((SELECT app.es_plataforma()) OR EXISTS (SELECT 1 FROM central.usuario u WHERE u.persona_id = persona.persona_id));
CREATE POLICY alta_plataforma ON central.persona FOR INSERT WITH CHECK ((SELECT app.es_plataforma()));
CREATE POLICY cambio_propio ON central.persona FOR UPDATE
  USING      ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()))
  WITH CHECK ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()));

-- La contraseña (su huella) solo la ve y cambia la propia persona o la plataforma, no el administrador de una organización.
CREATE POLICY propia_o_plataforma ON central.credencial FOR ALL
  USING      ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()))
  WITH CHECK ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()));

-- El segundo factor y sus códigos de respaldo: solo la propia persona o la plataforma, como la contraseña.
CREATE POLICY propia_o_plataforma ON central.factor_mfa FOR ALL
  USING      ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()))
  WITH CHECK ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()));
CREATE POLICY propia_o_plataforma ON central.mfa_codigo_recuperacion FOR ALL
  USING      ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()))
  WITH CHECK ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()));

CREATE POLICY propia_o_plataforma ON oauth.sesion FOR ALL
  USING      ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()))
  WITH CHECK ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()));

-- Catálogos: todos leen, solo la plataforma escribe.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['central.modulo', 'central.accion', 'central.permiso', 'central.cat_tipo_aplicacion', 'central.cat_criticidad',
                       'central.cat_estado_aplicacion', 'central.cat_entorno', 'central.cat_estado_version', 'central.catalogo_version', 'central.cat_tipo_evento', 'central.cat_tipo_token_accion'] LOOP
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
    ('central', 'dispositivo',    'usuario_id'),
    ('oauth',   'refresh_token',  'usuario_id'),
    ('oauth',   'token_revocado', 'usuario_id'),
    ('oauth',   'codigo_autorizacion', 'usuario_id')
  ) AS v(esquema, tabla, columna)
  LOOP
    EXECUTE format('CREATE POLICY por_padre ON %I.%I FOR ALL USING (EXISTS (SELECT 1 FROM central.usuario p WHERE p.usuario_id = %I.%I))',
                   h.esquema, h.tabla, h.tabla, h.columna);
  END LOOP;
END $$;

-- Bitácoras
CREATE POLICY lectura ON central.usuario_evento FOR SELECT
  USING (EXISTS (SELECT 1 FROM central.usuario u WHERE u.usuario_id = usuario_evento.usuario_id) OR (SELECT app.es_plataforma()));
-- La API no inserta directo (sin privilegio INSERT): lo hace app.evento_registrar, que comprueba la organización.
CREATE POLICY insercion_libre ON central.usuario_evento FOR INSERT WITH CHECK (false);
CREATE POLICY lectura ON central.audit_log FOR SELECT
  USING (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));
CREATE POLICY insercion ON central.audit_log FOR INSERT
  WITH CHECK (org_id IS NOT DISTINCT FROM (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));

-- Aplicaciones y sus credenciales OAuth: solo la plataforma las administra (la aplicación guarda contactos internos).
CREATE POLICY solo_plataforma ON central.aplicacion FOR ALL
  USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));
CREATE POLICY solo_plataforma ON central.aplicacion_version FOR ALL
  USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));
CREATE POLICY solo_plataforma ON oauth.credencial_cliente FOR ALL
  USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));

-- Migración desde los sistemas anteriores: solo la plataforma.
CREATE POLICY solo_plataforma ON central.mapeo_usuario_legado FOR ALL
  USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));

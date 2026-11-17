-- Reversa de V007: vuelve el OAuth anterior (sin PKCE, sin sesiones de SSO, sin claves de firma). Se pierden las sesiones, las claves de
-- firma y los códigos de autorización. Falla si hay clientes públicos (sin secreto): bórralos o ponles un secreto antes.
DROP FUNCTION app.clave_firma_rotar(text, text, text, text), app.clave_firma_publicas(), app.clave_firma_activa(), app.sesion_buscar(uuid);
DROP FUNCTION app.evento_registrar(text, bigint, bigint, uuid, inet, text, text);
DROP FUNCTION oauth.codigo_canjear(bigint, text, text, text);
DROP FUNCTION oauth.pkce_s256(text);
DROP FUNCTION app.cliente_oauth_buscar(text);
ALTER TABLE central.usuario_evento DROP CONSTRAINT usuario_evento_sesion_id_fkey;
DROP INDEX central.ix_usuario_evento_sesion_id;
ALTER TABLE central.usuario_evento ALTER COLUMN sesion_id TYPE TEXT USING NULL;
DELETE FROM oauth.codigo_autorizacion;
ALTER TABLE oauth.codigo_autorizacion DROP COLUMN code_challenge, DROP COLUMN code_challenge_method, DROP COLUMN sesion_id;
ALTER TABLE oauth.refresh_token DROP COLUMN sesion_id;
DROP TABLE oauth.sesion;
DROP FUNCTION oauth.trg_sesion_revocada();
DROP TABLE oauth.clave_firma;
ALTER TABLE oauth.credencial_cliente DROP CONSTRAINT ck_cliente_publico, DROP CONSTRAINT ck_cliente_confidencial, DROP COLUMN confidencial,
    ALTER COLUMN client_secret_hash SET NOT NULL;
CREATE FUNCTION app.cliente_oauth_buscar(p_client_id text)
RETURNS TABLE (cliente_id bigint, app_id bigint, entorno text, client_secret_hash text, grant_types text[], scopes text[], estado text, redirect_uris text[])
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT cliente_id, app_id, entorno, client_secret_hash, grant_types, scopes, estado, redirect_uris
  FROM oauth.credencial_cliente WHERE client_id = p_client_id
$$;

-- Registrar un evento de sesión (inicio, cierre, intento fallido, bloqueo...). Es la ÚNICA forma de escribir en la bitácora:
-- la API no tiene INSERT directo. Una petición de una organización solo puede registrar eventos de usuarios de su organización;
-- el sistema (sin organización en el contexto, como el propio servicio de autenticación de CENTRAL) puede registrar los de cualquiera.
-- p_usuario_id vacío = intento fallido de alguien que no se pudo identificar. Devuelve el id del evento, o vacío si no se permitió.
CREATE FUNCTION app.evento_registrar(p_tipo text, p_usuario_id bigint, p_app_id bigint DEFAULT NULL, p_sesion_id text DEFAULT NULL,
                                               p_ip inet DEFAULT NULL, p_user_agent text DEFAULT NULL, p_descripcion text DEFAULT NULL)
RETURNS bigint LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  INSERT INTO central.usuario_evento (usuario_id, tipo, app_id, sesion_id, ip, user_agent, descripcion)
  SELECT p_usuario_id, p_tipo, p_app_id, p_sesion_id, p_ip, p_user_agent, p_descripcion
  WHERE p_usuario_id IS NULL
     OR EXISTS (SELECT 1 FROM central.usuario u WHERE u.usuario_id = p_usuario_id
                AND (app.org_actual() IS NULL OR u.org_id = app.org_actual() OR app.es_plataforma()))
  RETURNING evento_id
$$;

REVOKE ALL ON FUNCTION app.cliente_oauth_buscar(text), app.evento_registrar(text, bigint, bigint, text, inet, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.cliente_oauth_buscar(text), app.evento_registrar(text, bigint, bigint, text, inet, text, text) TO central_api;

-- Canjear el código. Devuelve un resultado (ok, usado, vencido...) en vez de lanzar un error: así el
-- intento queda registrado. Una sola consulta: valida con CASE y solo gasta el código si todo está bien.
CREATE FUNCTION oauth.codigo_canjear(p_cliente_id bigint, p_codigo_hash text, p_redirect_uri text)
RETURNS TABLE (resultado text, usuario bigint, organizacion bigint, scopes_otorgados text[])
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
WITH c AS (
    SELECT cd.codigo_id, cd.usuario_id, cd.scopes, u.org_id,
           CASE WHEN cd.usado_en IS NOT NULL                            THEN 'usado'
                WHEN cd.expira_en < now()                               THEN 'vencido'
                WHEN cd.redirect_uri <> p_redirect_uri                  THEN 'redirect_distinta'   -- exacta, sin normalizar
                WHEN cl.estado <> 'activo'                              THEN 'cliente_inactivo'
                WHEN NOT p_redirect_uri = ANY (cl.redirect_uris)        THEN 'redirect_no_registrada'
                WHEN u.estado <> 'activo' OR u.deleted_at IS NOT NULL   THEN 'usuario_inactivo'
                WHEN o.estado <> 'activa' OR o.deleted_at IS NOT NULL   THEN 'organizacion_inactiva'
                ELSE 'ok' END AS res
    FROM oauth.codigo_autorizacion cd
    JOIN oauth.credencial_cliente cl ON cl.cliente_id = cd.cliente_id
    JOIN central.usuario u           ON u.usuario_id  = cd.usuario_id
    JOIN central.organizacion o      ON o.org_id = u.org_id
    WHERE cd.cliente_id = p_cliente_id AND cd.codigo_hash = p_codigo_hash
    FOR UPDATE OF cd
), gastado AS (
    UPDATE oauth.codigo_autorizacion SET usado_en = now()
    WHERE codigo_id IN (SELECT codigo_id FROM c WHERE res = 'ok') RETURNING 1
)
SELECT coalesce(c.res, 'invalido'),
       CASE WHEN c.res = 'ok' THEN c.usuario_id END,
       CASE WHEN c.res = 'ok' THEN c.org_id END,
       CASE WHEN c.res = 'ok' THEN c.scopes END
FROM (SELECT 1) AS uno LEFT JOIN c ON TRUE
$$;

-- Rotar el refresh token: entrega uno nuevo de la misma familia y deja el anterior «usado».
-- Si alguien presenta uno que ya se usó, se asume robo y se revoca la familia entera.
-- Una sola consulta con CASE: no hay ramas ni bucles y todo ocurre en una operación.
CREATE OR REPLACE FUNCTION oauth.rotar_refresh(p_cliente_id bigint, p_valor_hash text, p_nuevo_hash text, p_expira_en timestamptz)
RETURNS TABLE (resultado text, token_nuevo bigint, usuario bigint, organizacion bigint)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
WITH r AS (
    SELECT rt.token_id, rt.cliente_id, rt.usuario_id, rt.scopes, rt.familia_id, u.org_id,
           CASE WHEN rt.revocado                                        THEN 'revocado'
                WHEN rt.usado_en IS NOT NULL                            THEN 'reutilizado'   -- ya se usó: alguien lo repite
                WHEN rt.expira_en < now()                               THEN 'vencido'
                WHEN cl.estado <> 'activo'                              THEN 'cliente_inactivo'
                WHEN u.estado <> 'activo' OR u.deleted_at IS NOT NULL   THEN 'usuario_inactivo'
                WHEN o.estado <> 'activa' OR o.deleted_at IS NOT NULL   THEN 'organizacion_inactiva'
                ELSE 'ok' END AS res
    FROM oauth.refresh_token rt
    JOIN central.usuario u           ON u.usuario_id = rt.usuario_id
    JOIN central.organizacion o      ON o.org_id = u.org_id
    JOIN oauth.credencial_cliente cl ON cl.cliente_id = rt.cliente_id
    WHERE rt.cliente_id = p_cliente_id AND rt.valor_hash = p_valor_hash
    FOR UPDATE OF rt
), robo AS (
    UPDATE oauth.refresh_token SET revocado = TRUE, revocado_en = now()
    WHERE familia_id IN (SELECT familia_id FROM r WHERE res = 'reutilizado') AND NOT revocado RETURNING 1
), nuevo AS (
    INSERT INTO oauth.refresh_token (cliente_id, usuario_id, valor_hash, scopes, expira_en, familia_id)
    SELECT cliente_id, usuario_id, p_nuevo_hash, scopes, p_expira_en, familia_id FROM r WHERE res = 'ok' RETURNING token_id
), viejo AS (
    UPDATE oauth.refresh_token SET usado_en = now(), reemplazado_por = (SELECT token_id FROM nuevo)
    WHERE token_id IN (SELECT token_id FROM r WHERE res = 'ok') RETURNING 1
)
SELECT coalesce(r.res, 'invalido'),
       (SELECT token_id FROM nuevo),
       CASE WHEN r.res IN ('ok', 'reutilizado') THEN r.usuario_id END,
       CASE WHEN r.res = 'ok' THEN r.org_id END
FROM (SELECT 1) AS uno LEFT JOIN r ON TRUE
$$;

-- Cambiar la contraseña (la nueva ya viene con su huella). En una sola operación: guarda la anterior en el historial, pone la nueva,
-- borra los intentos fallidos, revoca todos los refresh tokens de la persona y hace que las aplicaciones rechacen los access tokens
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
  ), corte AS (
      UPDATE central.usuario SET tokens_validos_desde = now() WHERE persona_id = p_persona_id AND EXISTS (SELECT 1 FROM vieja) RETURNING 1
  )
  SELECT EXISTS (SELECT 1 FROM nueva)
$$;

-- Límites de los parámetros de seguridad, que ni una organización puede saltarse. Una función en vez de un CHECK largo: para
-- agregar un parámetro basta reemplazar esta función. Los parámetros que no están en la lista no tienen límite.
--   token de acceso 5 a 15 minutos (más corto no sirve y más largo deja una baja abierta demasiado tiempo), refresh token 1 a 90 días,
--   caché de permisos 0 a 300 segundos, intentos de contraseña 3 a 10, bloqueo 1 a 1440 minutos, largo mínimo de contraseña 8 a 128,
--   contraseñas anteriores que no se pueden repetir 0 a 24.
CREATE OR REPLACE FUNCTION central.parametro_valido(p_clave text, p_valor text) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $$
  WITH l AS (SELECT v.minimo, v.maximo FROM (VALUES
      ('token_acceso_minutos', 5, 15), ('refresh_dias', 1, 90), ('cache_permisos_segundos', 0, 300),
      ('login_intentos_max', 3, 10), ('login_bloqueo_minutos', 1, 1440), ('clave_largo_minimo', 8, 128), ('clave_historial', 0, 24)
  ) AS v(clave, minimo, maximo) WHERE v.clave = p_clave)
  SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM l) THEN TRUE
              WHEN p_valor !~ '^[0-9]{1,9}$' THEN FALSE
              ELSE p_valor::int BETWEEN (SELECT minimo FROM l) AND (SELECT maximo FROM l) END
$$;
REVOKE ALL ON FUNCTION oauth.codigo_canjear(bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION oauth.codigo_canjear(bigint, text, text) TO central_api;

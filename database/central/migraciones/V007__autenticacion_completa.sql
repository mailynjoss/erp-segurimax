-- V007 — Autenticación propia completa.
--   * PKCE (S256) obligatorio en el código de autorización; oauth.pkce_s256 y el verificador en oauth.codigo_canjear.
--   * Clientes públicos (móvil, escritorio): sin secreto; las cuentas de servicio siguen siendo confidenciales.
--   * Sesión de inicio de sesión (SSO): oauth.sesion; los códigos y los refresh tokens nacen de ella y cerrarla los cierra.
--   * Claves de firma de los tokens con rotación (oauth.clave_firma) y funciones para firmar y publicar el JWKS.
--   * La bitácora liga cada evento con su sesión; el parámetro sesion_horas fija cuánto dura una sesión.
-- Los códigos de autorización que había (duran 10 minutos como máximo) se borran: no traen challenge ni sesión.
-- Límites de los parámetros de seguridad, que ni una organización puede saltarse. Una función en vez de un CHECK largo: para
-- agregar un parámetro basta reemplazar esta función. Los parámetros que no están en la lista no tienen límite.
--   token de acceso 5 a 15 minutos (más corto no sirve y más largo deja una baja abierta demasiado tiempo), refresh token 1 a 90 días,
--   caché de permisos 0 a 300 segundos, intentos de contraseña 3 a 10, bloqueo 1 a 1440 minutos, largo mínimo de contraseña 8 a 128,
--   contraseñas anteriores que no se pueden repetir 0 a 24, y horas que dura una sesión de inicio de sesión 1 a 720.
CREATE OR REPLACE FUNCTION central.parametro_valido(p_clave text, p_valor text) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $$
  WITH l AS (SELECT v.minimo, v.maximo FROM (VALUES
      ('token_acceso_minutos', 5, 15), ('refresh_dias', 1, 90), ('cache_permisos_segundos', 0, 300),
      ('login_intentos_max', 3, 10), ('login_bloqueo_minutos', 1, 1440), ('clave_largo_minimo', 8, 128), ('clave_historial', 0, 24), ('sesion_horas', 1, 720)
  ) AS v(clave, minimo, maximo) WHERE v.clave = p_clave)
  SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM l) THEN TRUE
              WHEN p_valor !~ '^[0-9]{1,9}$' THEN FALSE
              ELSE p_valor::int BETWEEN (SELECT minimo FROM l) AND (SELECT maximo FROM l) END
$$;

ALTER TABLE oauth.credencial_cliente
    ALTER COLUMN client_secret_hash DROP NOT NULL,
    ADD COLUMN confidencial BOOLEAN NOT NULL DEFAULT TRUE,
    ADD CONSTRAINT ck_cliente_confidencial CHECK (confidencial = (client_secret_hash IS NOT NULL)),
    ADD CONSTRAINT ck_cliente_publico CHECK (confidencial OR tipo = 'aplicacion');

-- Sesión de inicio de sesión (SSO): la persona entra una vez y todas las aplicaciones comparten esa sesión. Los códigos de autorización
-- y los refresh tokens nacen de una sesión: cerrarla los invalida a todos (trigger sesion_revocada). La vida la fija sesion_horas.
-- La consulta de una sesión por su identificador (el de la cookie) es app.sesion_buscar; el resto, bajo el contexto de la persona.
CREATE TABLE oauth.sesion (
    sesion_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    persona_id        BIGINT NOT NULL REFERENCES central.persona(persona_id),
    ip                INET,
    user_agent        TEXT,
    creada_en         TIMESTAMPTZ NOT NULL DEFAULT now(),
    ultimo_uso_en     TIMESTAMPTZ NOT NULL DEFAULT now(),
    expira_en         TIMESTAMPTZ NOT NULL,
    mfa_verificado_en TIMESTAMPTZ,   -- cuándo pasó el segundo factor en esta sesión; vacío = solo contraseña
    revocada_en       TIMESTAMPTZ,
    CONSTRAINT ck_sesion_vida CHECK (expira_en <= creada_en + interval '30 days')
);
CREATE INDEX ix_sesion_persona_id ON oauth.sesion(persona_id);

-- Cerrar una sesión cierra sus refresh tokens en la misma operación.
CREATE OR REPLACE FUNCTION oauth.trg_sesion_revocada()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    UPDATE oauth.refresh_token SET revocado = TRUE, revocado_en = now() WHERE sesion_id = NEW.sesion_id AND NOT revocado;
    RETURN NULL;
END;
$$;
CREATE TRIGGER sesion_revocada AFTER UPDATE OF revocada_en ON oauth.sesion
    FOR EACH ROW WHEN (NEW.revocada_en IS NOT NULL AND OLD.revocada_en IS NULL) EXECUTE FUNCTION oauth.trg_sesion_revocada();

-- Claves con las que CENTRAL firma los tokens (JWT). Una sola está activa y firma; las retiradas siguen publicándose hasta que venzan los
-- tokens que firmaron; las revocadas ya no se publican. La clave privada se guarda CIFRADA por la API con una clave que no está en la
-- base. Nadie la toca directo: solo app.clave_firma_activa, app.clave_firma_publicas y app.clave_firma_rotar.
CREATE TABLE oauth.clave_firma (
    clave_id              BIGSERIAL PRIMARY KEY,
    kid                   TEXT NOT NULL,   -- el identificador que va en el encabezado del token y en el JWKS
    algoritmo             TEXT NOT NULL DEFAULT 'ES256' CONSTRAINT ck_clave_firma_algoritmo CHECK (algoritmo IN ('ES256', 'RS256')),
    clave_publica         TEXT NOT NULL,
    clave_privada_cifrada TEXT NOT NULL,
    estado                TEXT NOT NULL DEFAULT 'activa' CONSTRAINT ck_clave_firma_estado CHECK (estado IN ('activa', 'retirada', 'revocada')),
    creada_en             TIMESTAMPTZ NOT NULL DEFAULT now(),
    retirada_en           TIMESTAMPTZ,
    CONSTRAINT uq_clave_firma_kid UNIQUE (kid),
    CONSTRAINT ck_clave_firma_retirada CHECK ((estado = 'activa') = (retirada_en IS NULL))
);
-- como mucho una clave activa
CREATE UNIQUE INDEX uq_clave_firma_activa ON oauth.clave_firma((TRUE)) WHERE estado = 'activa';

ALTER TABLE oauth.refresh_token ADD COLUMN sesion_id UUID REFERENCES oauth.sesion(sesion_id);
CREATE INDEX ix_refresh_token_sesion_id ON oauth.refresh_token(sesion_id);

DELETE FROM oauth.codigo_autorizacion;
ALTER TABLE oauth.codigo_autorizacion
    ADD COLUMN code_challenge TEXT NOT NULL CONSTRAINT ck_codigo_challenge CHECK (code_challenge ~ '^[A-Za-z0-9_-]{43}$'),
    ADD COLUMN code_challenge_method TEXT NOT NULL DEFAULT 'S256' CONSTRAINT ck_codigo_metodo CHECK (code_challenge_method = 'S256'),
    ADD COLUMN sesion_id UUID NOT NULL REFERENCES oauth.sesion(sesion_id);
CREATE INDEX ix_codigo_autorizacion_sesion_id ON oauth.codigo_autorizacion(sesion_id);

ALTER TABLE central.usuario_evento ALTER COLUMN sesion_id TYPE UUID USING NULL;   -- los que había eran texto sin sesión que los respalde
ALTER TABLE central.usuario_evento ADD CONSTRAINT usuario_evento_sesion_id_fkey FOREIGN KEY (sesion_id) REFERENCES oauth.sesion(sesion_id);
CREATE INDEX ix_usuario_evento_sesion_id ON central.usuario_evento(sesion_id);

DROP FUNCTION app.evento_registrar(text, bigint, bigint, text, inet, text, text);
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

DROP FUNCTION oauth.codigo_canjear(bigint, text, text);
-- PKCE (RFC 7636), método S256: el «challenge» es el SHA-256 del verificador en base64 sin relleno y apto para URL. El verificador debe
-- tener de 43 a 128 caracteres; si no los tiene, devuelve vacío. La aplicación manda el challenge al pedir el código y el verificador al canjearlo.
CREATE OR REPLACE FUNCTION oauth.pkce_s256(p_verifier text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN p_verifier ~ '^[A-Za-z0-9._~-]{43,128}$'
              THEN translate(rtrim(encode(digest(p_verifier, 'sha256'), 'base64'), '='), '+/', '-_') END
$$;

-- Canjear el código. Devuelve un resultado (ok, usado, vencido, pkce_invalido...) en vez de lanzar un error: así el
-- intento queda registrado. Una sola consulta: valida con CASE y solo gasta el código si todo está bien. Exige el verificador PKCE
-- (el que corresponde al challenge con que se pidió el código) y que la sesión de inicio de sesión siga abierta. Devuelve también la sesión,
-- para que los refresh tokens que nazcan de este código queden ligados a ella.
CREATE OR REPLACE FUNCTION oauth.codigo_canjear(p_cliente_id bigint, p_codigo_hash text, p_redirect_uri text, p_code_verifier text)
RETURNS TABLE (resultado text, usuario bigint, organizacion bigint, scopes_otorgados text[], sesion uuid)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
WITH c AS (
    SELECT cd.codigo_id, cd.usuario_id, cd.scopes, cd.sesion_id, u.org_id,
           CASE WHEN cd.usado_en IS NOT NULL                            THEN 'usado'
                WHEN cd.expira_en < now()                               THEN 'vencido'
                WHEN cd.redirect_uri <> p_redirect_uri                  THEN 'redirect_distinta'   -- exacta, sin normalizar
                WHEN cl.estado <> 'activo'                              THEN 'cliente_inactivo'
                WHEN NOT p_redirect_uri = ANY (cl.redirect_uris)        THEN 'redirect_no_registrada'
                WHEN cd.code_challenge IS DISTINCT FROM oauth.pkce_s256(p_code_verifier) THEN 'pkce_invalido'
                WHEN s.revocada_en IS NOT NULL OR s.expira_en < now()   THEN 'sesion_inactiva'
                WHEN u.estado <> 'activo' OR u.deleted_at IS NOT NULL   THEN 'usuario_inactivo'
                WHEN o.estado <> 'activa' OR o.deleted_at IS NOT NULL   THEN 'organizacion_inactiva'
                ELSE 'ok' END AS res
    FROM oauth.codigo_autorizacion cd
    JOIN oauth.credencial_cliente cl ON cl.cliente_id = cd.cliente_id
    JOIN oauth.sesion s              ON s.sesion_id   = cd.sesion_id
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
       CASE WHEN c.res = 'ok' THEN c.scopes END,
       CASE WHEN c.res = 'ok' THEN c.sesion_id END
FROM (SELECT 1) AS uno LEFT JOIN c ON TRUE
$$;

-- Rotar el refresh token: entrega uno nuevo de la misma familia y deja el anterior «usado».
-- Si alguien presenta uno que ya se usó, se asume robo y se revoca la familia entera.
-- Si el refresh nació de una sesión de inicio de sesión (SSO) y esa sesión se cerró o venció, no rota. El nuevo hereda la sesión.
-- Una sola consulta con CASE: no hay ramas ni bucles y todo ocurre en una operación.
CREATE OR REPLACE FUNCTION oauth.rotar_refresh(p_cliente_id bigint, p_valor_hash text, p_nuevo_hash text, p_expira_en timestamptz)
RETURNS TABLE (resultado text, token_nuevo bigint, usuario bigint, organizacion bigint)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
WITH r AS (
    SELECT rt.token_id, rt.cliente_id, rt.usuario_id, rt.scopes, rt.familia_id, rt.sesion_id, u.org_id,
           CASE WHEN rt.revocado                                        THEN 'revocado'
                WHEN rt.usado_en IS NOT NULL                            THEN 'reutilizado'   -- ya se usó: alguien lo repite
                WHEN rt.expira_en < now()                               THEN 'vencido'
                WHEN cl.estado <> 'activo'                              THEN 'cliente_inactivo'
                WHEN s.sesion_id IS NOT NULL AND (s.revocada_en IS NOT NULL OR s.expira_en < now()) THEN 'sesion_inactiva'
                WHEN u.estado <> 'activo' OR u.deleted_at IS NOT NULL   THEN 'usuario_inactivo'
                WHEN o.estado <> 'activa' OR o.deleted_at IS NOT NULL   THEN 'organizacion_inactiva'
                ELSE 'ok' END AS res
    FROM oauth.refresh_token rt
    JOIN central.usuario u           ON u.usuario_id = rt.usuario_id
    JOIN central.organizacion o      ON o.org_id = u.org_id
    JOIN oauth.credencial_cliente cl ON cl.cliente_id = rt.cliente_id
    LEFT JOIN oauth.sesion s         ON s.sesion_id = rt.sesion_id
    WHERE rt.cliente_id = p_cliente_id AND rt.valor_hash = p_valor_hash
    FOR UPDATE OF rt
), robo AS (
    UPDATE oauth.refresh_token SET revocado = TRUE, revocado_en = now()
    WHERE familia_id IN (SELECT familia_id FROM r WHERE res = 'reutilizado') AND NOT revocado RETURNING 1
), nuevo AS (
    INSERT INTO oauth.refresh_token (cliente_id, usuario_id, valor_hash, scopes, expira_en, familia_id, sesion_id)
    SELECT cliente_id, usuario_id, p_nuevo_hash, scopes, p_expira_en, familia_id, sesion_id FROM r WHERE res = 'ok' RETURNING token_id
), viejo AS (
    UPDATE oauth.refresh_token SET usado_en = now(), reemplazado_por = (SELECT token_id FROM nuevo)
    WHERE token_id IN (SELECT token_id FROM r WHERE res = 'ok') RETURNING 1
), toque AS (
    UPDATE oauth.sesion SET ultimo_uso_en = now() WHERE sesion_id IN (SELECT sesion_id FROM r WHERE res = 'ok') RETURNING 1
)
SELECT coalesce(r.res, 'invalido'),
       (SELECT token_id FROM nuevo),
       CASE WHEN r.res IN ('ok', 'reutilizado') THEN r.usuario_id END,
       CASE WHEN r.res = 'ok' THEN r.org_id END
FROM (SELECT 1) AS uno LEFT JOIN r ON TRUE
$$;

DROP FUNCTION app.cliente_oauth_buscar(text);
CREATE OR REPLACE FUNCTION app.cliente_oauth_buscar(p_client_id text)
RETURNS TABLE (cliente_id bigint, app_id bigint, entorno text, confidencial boolean, client_secret_hash text, grant_types text[], scopes text[], estado text, redirect_uris text[])
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT cliente_id, app_id, entorno, confidencial, client_secret_hash, grant_types, scopes, estado, redirect_uris
  FROM oauth.credencial_cliente WHERE client_id = p_client_id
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
  ), corte AS (
      UPDATE central.usuario SET tokens_validos_desde = now() WHERE persona_id = p_persona_id AND EXISTS (SELECT 1 FROM vieja) RETURNING 1
  )
  SELECT EXISTS (SELECT 1 FROM nueva)
$$;

ALTER TABLE oauth.sesion ENABLE ROW LEVEL SECURITY;
ALTER TABLE oauth.sesion FORCE ROW LEVEL SECURITY;
ALTER TABLE oauth.clave_firma ENABLE ROW LEVEL SECURITY;
ALTER TABLE oauth.clave_firma FORCE ROW LEVEL SECURITY;
-- La sesión: la propia persona o la plataforma, como la contraseña. clave_firma no tiene política: solo las funciones la tocan.
CREATE POLICY propia_o_plataforma ON oauth.sesion FOR ALL
  USING      ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()))
  WITH CHECK ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()));
CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON oauth.clave_firma
    FOR EACH ROW EXECUTE FUNCTION central.trg_auditar('clave_id');

REVOKE ALL ON oauth.clave_firma FROM central_api;   -- las claves de firma solo las tocan las funciones de CENTRAL
REVOKE ALL ON FUNCTION app.sesion_buscar(uuid), app.clave_firma_activa(), app.clave_firma_publicas(), app.clave_firma_rotar(text, text, text, text), app.cliente_oauth_buscar(text), app.evento_registrar(text, bigint, bigint, uuid, inet, text, text), oauth.codigo_canjear(bigint, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.sesion_buscar(uuid), app.clave_firma_activa(), app.clave_firma_publicas(), app.clave_firma_rotar(text, text, text, text), app.cliente_oauth_buscar(text), app.evento_registrar(text, bigint, bigint, uuid, inet, text, text), oauth.codigo_canjear(bigint, text, text, text) TO central_api;

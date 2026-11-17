-- V005 — Contraseñas robustas y recuperación de acceso.
--   * credencial: cuándo se cambió, marca «debe cambiarla al entrar», intentos fallidos y bloqueo temporal.
--   * historial de contraseñas (para no repetirlas) y enlaces de un solo uso por correo (recuperar, verificar, invitar).
--   * persona.email_verificado_en, que se borra si cambia el correo.
--   * límites de seguridad de los parámetros en una función (central.parametro_valido), con los parámetros nuevos de contraseñas.
--   * app.login_buscar entrega ahora persona_id, debe_cambiar y bloqueada_hasta; funciones para fallos, éxito, cambio de contraseña
--     e historial; la API ya no puede modificar la credencial a mano (solo con esas funciones).
--   * la auditoría no registra los contadores (intentos, último paso) y tampoco guarda los secretos de las tablas que vienen.
ALTER TABLE central.credencial
    ADD COLUMN cambiada_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    ADD COLUMN debe_cambiar BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN intentos_fallidos INT NOT NULL DEFAULT 0 CONSTRAINT ck_credencial_intentos CHECK (intentos_fallidos >= 0),
    ADD COLUMN bloqueada_hasta TIMESTAMPTZ;
ALTER TABLE central.persona ADD COLUMN email_verificado_en TIMESTAMPTZ;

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

ALTER TABLE central.parametro_config
    DROP CONSTRAINT ck_parametro_limites,
    ADD CONSTRAINT ck_parametro_limites CHECK (central.parametro_valido(clave, valor));

CREATE TABLE central.cat_tipo_token_accion (
    codigo TEXT PRIMARY KEY,
    nombre TEXT NOT NULL,
    orden  SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT TRUE
);
INSERT INTO central.cat_tipo_token_accion (codigo, nombre, orden) VALUES
    ('recuperacion', 'Recuperar la contraseña', 1), ('verificacion_email', 'Verificar el correo', 2), ('invitacion', 'Invitación a crear la contraseña', 3);

-- Contraseñas anteriores de una persona (solo su huella), para que no se repitan. La API compara la contraseña nueva con las últimas
-- (app.clave_historial) antes de cambiarla. Solo las funciones de CENTRAL la leen y la escriben.
CREATE TABLE central.credencial_historial (
    historial_id  BIGSERIAL PRIMARY KEY,
    persona_id    BIGINT NOT NULL REFERENCES central.persona(persona_id),
    hash_password TEXT NOT NULL,
    creada_en     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_credencial_historial_persona ON central.credencial_historial(persona_id, creada_en DESC);

-- Enlaces de un solo uso que se mandan por correo: recuperar la contraseña, verificar el correo, invitar a una persona. Solo se guarda
-- la huella del valor. Vive pocas horas como máximo y un token nuevo del mismo tipo anula el anterior (app.token_accion_crear / _canjear).
CREATE TABLE central.token_accion (
    token_id      BIGSERIAL PRIMARY KEY,
    persona_id    BIGINT NOT NULL REFERENCES central.persona(persona_id),
    tipo          TEXT   NOT NULL REFERENCES central.cat_tipo_token_accion(codigo),
    valor_hash    TEXT   NOT NULL,
    email_destino CITEXT NOT NULL,   -- el correo al que se mandó: si la persona lo cambia después, el enlace viejo no verifica el nuevo
    expira_en     TIMESTAMPTZ NOT NULL,
    usado_en      TIMESTAMPTZ,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_token_accion_vida CHECK (expira_en <= created_at + interval '24 hours'),
    CONSTRAINT uq_token_accion_valor UNIQUE (valor_hash)
);
CREATE INDEX ix_token_accion_persona_id ON central.token_accion(persona_id);
CREATE INDEX ix_token_accion_tipo ON central.token_accion(tipo);

-- Cambiar el correo deja de estar verificado: hay que verificar el nuevo.
CREATE OR REPLACE FUNCTION central.trg_persona_email_cambio()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.email_verificado_en := NULL;
    RETURN NEW;
END;
$$;
CREATE TRIGGER email_cambio BEFORE UPDATE OF email ON central.persona
    FOR EACH ROW WHEN (NEW.email IS DISTINCT FROM OLD.email) EXECUTE FUNCTION central.trg_persona_email_cambio();

CREATE OR REPLACE FUNCTION central.trg_auditar()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
    c_secretos CONSTANT text[] := ARRAY['hash_password','token_cifrado','client_secret_hash','valor_hash','secreto_cifrado','codigo_hash','clave_privada_cifrada'];
    -- cambios que no son un cambio «de verdad»: contadores que sube cada intento o cada código usado; la bitácora de sesión ya los anota
    c_ruido CONSTANT text[] := ARRAY['updated_at','intentos_fallidos','bloqueada_hasta','ultimo_paso','ultimo_uso_en'];
    v_antes jsonb; v_despues jsonb; v_fila jsonb; v_id bigint;
BEGIN
    IF TG_OP <> 'INSERT' THEN v_antes   := to_jsonb(OLD) - c_secretos; END IF;
    IF TG_OP <> 'DELETE' THEN v_despues := to_jsonb(NEW) - c_secretos; END IF;
    IF TG_OP = 'UPDATE' AND (v_antes - c_ruido) = (v_despues - c_ruido) THEN
        RETURN NULL;   -- nada cambió de verdad
    END IF;
    v_fila := coalesce(v_despues, v_antes);
    -- la clave puede no ser numérica (token_revocado usa el jti): entonces entidad_id queda vacío y el dato va en la fila
    v_id := CASE WHEN (v_fila ->> TG_ARGV[0]) ~ '^[0-9]+$' THEN (v_fila ->> TG_ARGV[0])::bigint END;
    INSERT INTO central.audit_log(org_id, usuario_id, entidad, entidad_id, accion, datos_antes, datos_despues)
    VALUES (coalesce((v_fila ->> 'org_id')::bigint, CASE WHEN TG_TABLE_NAME = 'organizacion' THEN v_id END,
                     -- tablas hijas del usuario: la organización es la de ese usuario
                     (SELECT org_id FROM central.usuario WHERE usuario_id = (v_fila ->> 'usuario_id')::bigint),
                     -- persona, credencial y catálogos no tienen organización: se anota la de quien hizo el cambio
                     app.org_actual()),
            -- solo si el usuario del contexto existe: la auditoría nunca debe tumbar la operación
            (SELECT usuario_id FROM central.usuario WHERE usuario_id = app.usuario_actual()),
            TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME, v_id, lower(TG_OP), v_antes, v_despues);
    RETURN NULL;
END;
$$;

DROP FUNCTION app.login_buscar(public.citext);
CREATE FUNCTION app.login_buscar(p_email public.citext)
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

ALTER TABLE central.cat_tipo_token_accion ENABLE ROW LEVEL SECURITY;
ALTER TABLE central.cat_tipo_token_accion FORCE ROW LEVEL SECURITY;
ALTER TABLE central.credencial_historial ENABLE ROW LEVEL SECURITY;
ALTER TABLE central.credencial_historial FORCE ROW LEVEL SECURITY;
ALTER TABLE central.token_accion ENABLE ROW LEVEL SECURITY;
ALTER TABLE central.token_accion FORCE ROW LEVEL SECURITY;
CREATE POLICY lectura_todos ON central.cat_tipo_token_accion FOR SELECT USING (true);
CREATE POLICY escritura_plataforma ON central.cat_tipo_token_accion FOR ALL
    USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));
-- credencial_historial y token_accion no tienen política: nadie las toca directo, solo las funciones de CENTRAL.
CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON central.cat_tipo_token_accion
    FOR EACH ROW EXECUTE FUNCTION central.trg_auditar('codigo');

REVOKE UPDATE ON central.credencial FROM central_api;   -- la contraseña y sus contadores solo cambian con app.clave_cambiar, app.login_fallido y app.login_exitoso
REVOKE ALL ON central.credencial_historial, central.token_accion FROM central_api;   -- solo las funciones de CENTRAL los tocan
REVOKE ALL ON FUNCTION app.login_buscar(public.citext), app.login_fallido(bigint), app.login_exitoso(bigint), app.clave_cambiar(bigint, text, boolean), app.clave_historial(bigint, int), app.token_accion_crear(bigint, text, text, timestamptz), app.token_accion_canjear(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.login_buscar(public.citext), app.login_fallido(bigint), app.login_exitoso(bigint), app.clave_cambiar(bigint, text, boolean), app.clave_historial(bigint, int), app.token_accion_crear(bigint, text, text, timestamptz), app.token_accion_canjear(text, text) TO central_api;

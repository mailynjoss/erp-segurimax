-- V009 — Correcciones de la auditoría 2026-10-24 (continuación de V008).
--   * push_token no se guarda en audit_log.
--   * Cambiar la contraseña anula los enlaces de recuperación pendientes.
--   * En una petición de la API, otorgado_por y vigente_desde de una asignación los pone la base, no quien escribe.
--   * La huella de contraseña debe ser bcrypt o argon2, y el correo debe parecer un correo (NOT VALID: no revisa filas anteriores).
--   * central_api ya no borra credenciales, segundos factores, códigos de respaldo ni sesiones.
CREATE OR REPLACE FUNCTION central.trg_auditar()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
    c_secretos CONSTANT text[] := ARRAY['hash_password','token_cifrado','client_secret_hash','valor_hash','secreto_cifrado','codigo_hash','clave_privada_cifrada','push_token'];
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
CREATE OR REPLACE FUNCTION central.trg_asignacion_alta()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    -- en una petición de la API, quién otorga y desde cuándo no lo decide quien escribe (seeds y migraciones conservan sus valores)
    IF app.org_actual() IS NOT NULL THEN
        NEW.otorgado_por := app.usuario_actual();
        NEW.vigente_desde := now();
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER asignacion_alta BEFORE INSERT ON central.usuario_rol FOR EACH ROW EXECUTE FUNCTION central.trg_asignacion_alta();
CREATE TRIGGER asignacion_alta BEFORE INSERT ON central.rol_permiso FOR EACH ROW EXECUTE FUNCTION central.trg_asignacion_alta();
ALTER TABLE central.credencial ADD CONSTRAINT ck_credencial_hash
    CHECK (hash_password ~ '^\$(2[aby]\$[0-9]{2}\$|argon2(id|i|d)\$)') NOT VALID;   -- solo huellas bcrypt o argon2 (las filas de antes no se revisan)
ALTER TABLE central.persona ADD CONSTRAINT ck_persona_email
    CHECK (email ~ '^[^@[:space:]]+@[^@[:space:]]+$') NOT VALID;
REVOKE DELETE ON central.credencial, central.factor_mfa, central.mfa_codigo_recuperacion, oauth.sesion FROM central_api;   -- se cierran o se desactivan, no se borran

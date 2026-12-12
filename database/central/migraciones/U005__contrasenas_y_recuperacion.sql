-- Reversa de V005: vuelve la credencial sencilla (sin contadores, bloqueo ni historial) y el login anterior.
-- Las contraseñas anteriores y los enlaces de un solo uso se pierden.
DROP FUNCTION app.token_accion_canjear(text, text), app.token_accion_crear(bigint, text, text, timestamptz), app.clave_historial(bigint, int),
              app.clave_cambiar(bigint, text, boolean), app.login_exitoso(bigint), app.login_fallido(bigint), app.login_buscar(public.citext);
CREATE FUNCTION app.login_buscar(p_email public.citext)
RETURNS TABLE (usuario_id bigint, org_id bigint, hash_password text, estado text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT u.usuario_id, u.org_id, c.hash_password, u.estado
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

REVOKE ALL ON FUNCTION app.login_buscar(public.citext) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.login_buscar(public.citext) TO central_api;
DROP TABLE central.token_accion;
DROP TABLE central.credencial_historial;
DROP TABLE central.cat_tipo_token_accion;
DROP TRIGGER email_cambio ON central.persona;
DROP FUNCTION central.trg_persona_email_cambio();
ALTER TABLE central.persona DROP COLUMN email_verificado_en;
GRANT UPDATE ON central.credencial TO central_api;
ALTER TABLE central.credencial DROP COLUMN cambiada_en, DROP COLUMN debe_cambiar, DROP COLUMN intentos_fallidos, DROP COLUMN bloqueada_hasta;
ALTER TABLE central.parametro_config
    DROP CONSTRAINT ck_parametro_limites,
    ADD CONSTRAINT ck_parametro_limites CHECK (CASE WHEN clave NOT IN ('token_acceso_minutos', 'refresh_dias', 'cache_permisos_segundos') THEN TRUE
                                                WHEN valor !~ '^[0-9]+$' THEN FALSE
                                                ELSE valor::int BETWEEN CASE clave WHEN 'cache_permisos_segundos' THEN 0 WHEN 'refresh_dias' THEN 1 ELSE 5 END
                                                                    AND CASE clave WHEN 'token_acceso_minutos' THEN 15 WHEN 'refresh_dias' THEN 90 ELSE 300 END END);
DROP FUNCTION central.parametro_valido(text, text);
CREATE OR REPLACE FUNCTION central.trg_auditar()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
    c_secretos CONSTANT text[] := ARRAY['hash_password','token_cifrado','client_secret_hash','valor_hash'];
    v_antes jsonb; v_despues jsonb; v_fila jsonb; v_id bigint;
BEGIN
    IF TG_OP <> 'INSERT' THEN v_antes   := to_jsonb(OLD) - c_secretos; END IF;
    IF TG_OP <> 'DELETE' THEN v_despues := to_jsonb(NEW) - c_secretos; END IF;
    IF TG_OP = 'UPDATE' AND (v_antes - 'updated_at') = (v_despues - 'updated_at') THEN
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

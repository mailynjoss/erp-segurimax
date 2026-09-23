-- ============================================================
-- 008_oauth_web_client.sql
-- Registra el cliente OAuth2 interno para el frontend web.
-- Todos los logins por password (POST /auth/login) se asocian
-- a este cliente. client_secret no se usa en el flujo de
-- password grant (autenticación de usuario, no de cliente).
-- ============================================================

INSERT INTO oauth.credencial_cliente
    (nombre, client_id, client_secret, redirect_uris, grant_types, estado)
VALUES (
    'SERLOGIN Web App',
    'serlogin-web',
    'INTERNAL_NO_APLICA',
    ARRAY['http://localhost:3000/callback'],
    ARRAY['authorization_code', 'refresh_token'],
    'activo'
);

COMMENT ON TABLE oauth.credencial_cliente IS
    'client_id=serlogin-web es el cliente interno para el frontend. client_secret no se valida en flujo de password (autenticación de usuario).';

-- ============================================================
-- 003_oauth.sql
-- Schema OAUTH: credenciales de cliente OAuth2, refresh tokens,
-- lista negra de JWT. Estado de runtime — filas efímeras.
-- ============================================================

-- ── Clientes OAuth2 ───────────────────────────────────────────
-- Una fila por aplicación que consume la API (web-frontend,
-- app móvil, integración externa).

CREATE TABLE oauth.credencial_cliente (
    cliente_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nombre          TEXT NOT NULL,
    client_id       TEXT NOT NULL UNIQUE,
    client_secret   TEXT NOT NULL,
    redirect_uris   TEXT[],
    grant_types     TEXT[] NOT NULL
                        CHECK (array_length(grant_types, 1) >= 1
                            AND grant_types <@ ARRAY[
                                'authorization_code', 'refresh_token', 'client_credentials'
                            ]),
    estado          TEXT NOT NULL DEFAULT 'activo'
                        CHECK (estado IN ('activo', 'inactivo')),
    creado_en       TIMESTAMPTZ NOT NULL DEFAULT now(),
    actualizado_en  TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE oauth.credencial_cliente IS
    'Credenciales del cliente OAuth2 (la app, no el usuario). client_secret guarda el HASH (bcrypt/argon2), nunca texto plano.';

CREATE TRIGGER trg_credencial_cliente_actualizado
    BEFORE UPDATE ON oauth.credencial_cliente
    FOR EACH ROW EXECUTE FUNCTION central.f_actualizar_timestamp();

-- ── Refresh tokens ────────────────────────────────────────────
-- Una fila = una sesión activa (usuario + cliente + dispositivo).
-- valor guarda el HASH del token, nunca el texto plano.

CREATE TABLE oauth.refresh_token (
    token_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    valor       TEXT NOT NULL UNIQUE,
    cliente_id  BIGINT NOT NULL REFERENCES oauth.credencial_cliente(cliente_id) ON DELETE CASCADE,
    usuario_id  BIGINT NOT NULL REFERENCES central.usuario(usuario_id) ON DELETE CASCADE,
    org_id      BIGINT NOT NULL REFERENCES central.organizacion(org_id) ON DELETE RESTRICT,
    scope       TEXT NOT NULL,
    dispositivo TEXT,
    creado_en   TIMESTAMPTZ NOT NULL DEFAULT now(),
    ultimo_uso  TIMESTAMPTZ,
    expira_en   TIMESTAMPTZ NOT NULL,
    revocado    BOOLEAN NOT NULL DEFAULT false,
    revocado_en TIMESTAMPTZ,

    CONSTRAINT chk_revocado_coherente CHECK (
        revocado = (revocado_en IS NOT NULL))
);

COMMENT ON TABLE oauth.refresh_token IS
    'Una fila = una sesión activa. valor = HASH del refresh token. Se revoca en logout; expira automáticamente según expira_en.';

CREATE INDEX ix_refresh_usuario ON oauth.refresh_token (usuario_id)
    WHERE NOT revocado;

-- ── Lista negra de JWT ────────────────────────────────────────
-- Solo para access_tokens invalidados antes de su expiración
-- natural (logout forzado, bloqueo de cuenta). El access_token
-- normal no se consulta contra la BD.

CREATE TABLE oauth.token_revocado (
    jti         TEXT PRIMARY KEY,
    usuario_id  BIGINT REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    motivo      TEXT,
    revocado_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    expira_en   TIMESTAMPTZ NOT NULL
);

COMMENT ON TABLE oauth.token_revocado IS
    'Lista negra de access_tokens (JWT) revocados antes de expirar, identificados por el claim "jti". Purgar periódicamente las filas con expira_en < now().';

CREATE INDEX ix_token_revocado_expira ON oauth.token_revocado (expira_en);

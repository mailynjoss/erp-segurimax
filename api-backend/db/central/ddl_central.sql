-- =====================================================================
-- SERLOGIN — Base de datos CENTRAL (identidad y permisos)
-- Base: serlogin_central · Motor: PostgreSQL 15+
-- Versión: 3.0
-- =====================================================================
-- Esta base es COMPARTIDA por varios sistemas (ERP, GPS, panel de auditoría…).
-- Guarda quién eres y qué puedes: organizaciones, usuarios, credenciales,
-- roles y permisos, aplicaciones OAuth. NADA del negocio vive aquí.
--
-- Cada sistema tiene su propia base de negocio con un esquema `registry` que
-- replica lo mínimo de organizacion y usuario (id, nombre, tipo, estado) para
-- poder poner claves foráneas locales: entre bases no hay FK. La réplica la
-- mantiene el backend en la misma operación que cambia el dato aquí.
--
-- Se carga junto con rls_central.sql, que va después.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS citext;

DO $$ BEGIN
    EXECUTE format('ALTER DATABASE %I SET timezone TO %L', current_database(), 'America/Guayaquil');
END $$;
SET timezone TO 'America/Guayaquil';

CREATE SCHEMA IF NOT EXISTS central;
CREATE SCHEMA IF NOT EXISTS oauth;
CREATE SCHEMA IF NOT EXISTS app;

-- Contexto de la petición: SELECT set_config('app.org_id','5',true), set_config('app.usuario_id','42',true);
CREATE OR REPLACE FUNCTION app.org_actual() RETURNS bigint
LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT nullif(current_setting('app.org_id', true), '')::bigint
$$;
CREATE OR REPLACE FUNCTION app.usuario_actual() RETURNS bigint
LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT nullif(current_setting('app.usuario_id', true), '')::bigint
$$;
CREATE OR REPLACE FUNCTION app.es_plataforma() RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1 FROM central.organizacion
        WHERE org_id = app.org_actual() AND tipo = 'serlogin' AND estado = 'activa' AND deleted_at IS NULL);
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_set_updated_at()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;


-- =====================================================================
-- IDENTIDAD
-- =====================================================================

CREATE TABLE central.organizacion (
    org_id       BIGSERIAL PRIMARY KEY,
    slug         CITEXT NOT NULL,
    nombre       TEXT   NOT NULL,
    ruc          TEXT   NOT NULL,
    tipo         TEXT   NOT NULL CONSTRAINT ck_organizacion_tipo CHECK (tipo IN ('serlogin','segurimax','cliente')),
    estado       TEXT   NOT NULL DEFAULT 'activa'
                        CONSTRAINT ck_organizacion_estado CHECK (estado IN ('activa','suspendida','baja')),
    pais         CHAR(2) NOT NULL DEFAULT 'EC',
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at   TIMESTAMPTZ
);
-- Únicos solo entre las activas: una organización dada de baja libera su slug y su RUC.
CREATE UNIQUE INDEX uq_organizacion_slug ON central.organizacion(slug) WHERE deleted_at IS NULL;
CREATE UNIQUE INDEX uq_organizacion_ruc  ON central.organizacion(pais, ruc) WHERE deleted_at IS NULL;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.organizacion
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE central.usuario (
    usuario_id       BIGSERIAL PRIMARY KEY,
    org_id           BIGINT NOT NULL REFERENCES central.organizacion(org_id),
    empleado_id      BIGINT,  -- gancho RRHH
    email            CITEXT NOT NULL,
    tipo_documento   TEXT   NOT NULL CONSTRAINT ck_usuario_tipo_documento CHECK (tipo_documento IN ('cedula','ruc','pasaporte')),
    documento        TEXT   NOT NULL,
    nombres          TEXT   NOT NULL,
    estado           TEXT   NOT NULL DEFAULT 'activo'
                            CONSTRAINT ck_usuario_estado CHECK (estado IN ('activo','inactivo','bloqueado')),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at       TIMESTAMPTZ
);
CREATE INDEX ix_usuario_org ON central.usuario(org_id);
CREATE UNIQUE INDEX uq_usuario_email     ON central.usuario(org_id, email) WHERE deleted_at IS NULL;
CREATE UNIQUE INDEX uq_usuario_documento ON central.usuario(org_id, tipo_documento, documento) WHERE deleted_at IS NULL;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.usuario
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE central.credencial (
    credencial_id  BIGSERIAL PRIMARY KEY,
    usuario_id     BIGINT NOT NULL REFERENCES central.usuario(usuario_id),
    hash_password  TEXT   NOT NULL,
    activo         BOOLEAN NOT NULL DEFAULT TRUE,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_credencial_usuario UNIQUE (usuario_id)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.credencial
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE central.modulo (
    modulo_id  BIGSERIAL PRIMARY KEY,
    codigo     TEXT NOT NULL,
    nombre     TEXT NOT NULL,
    activo     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_modulo_codigo UNIQUE (codigo)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.modulo
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE central.accion (
    accion_id  BIGSERIAL PRIMARY KEY,
    modulo_id  BIGINT NOT NULL REFERENCES central.modulo(modulo_id),
    codigo     TEXT   NOT NULL,
    nombre     TEXT   NOT NULL,
    activo     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_accion_codigo UNIQUE (modulo_id, codigo)
);

CREATE TABLE central.permiso (
    permiso_id BIGSERIAL PRIMARY KEY,
    modulo_id  BIGINT NOT NULL REFERENCES central.modulo(modulo_id),
    accion_id  BIGINT NOT NULL REFERENCES central.accion(accion_id),
    codigo     TEXT   NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_permiso_codigo UNIQUE (codigo)
);

CREATE TABLE central.rol (
    rol_id     BIGSERIAL PRIMARY KEY,
    org_id     BIGINT REFERENCES central.organizacion(org_id),  -- NULL = rol global
    nombre     TEXT   NOT NULL,
    activo     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- sin NULLS NOT DISTINCT, dos roles globales (org_id NULL) podrían llamarse igual
    CONSTRAINT uq_rol_nombre UNIQUE NULLS NOT DISTINCT (org_id, nombre)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.rol
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE central.rol_permiso (
    rol_permiso_id BIGSERIAL PRIMARY KEY,
    rol_id     BIGINT NOT NULL REFERENCES central.rol(rol_id) ON DELETE CASCADE,
    permiso_id BIGINT NOT NULL REFERENCES central.permiso(permiso_id) ON DELETE CASCADE,
    CONSTRAINT uq_rol_permiso UNIQUE (rol_id, permiso_id)
);

CREATE TABLE central.usuario_rol (
    usuario_rol_id BIGSERIAL PRIMARY KEY,
    usuario_id BIGINT NOT NULL REFERENCES central.usuario(usuario_id) ON DELETE CASCADE,
    rol_id     BIGINT NOT NULL REFERENCES central.rol(rol_id) ON DELETE CASCADE,
    CONSTRAINT uq_usuario_rol UNIQUE (usuario_id, rol_id)
);

CREATE TABLE central.dispositivo (
    dispositivo_id BIGSERIAL PRIMARY KEY,
    usuario_id     BIGINT NOT NULL REFERENCES central.usuario(usuario_id) ON DELETE CASCADE,
    plataforma     TEXT NOT NULL CONSTRAINT ck_dispositivo_plataforma CHECK (plataforma IN ('ios','android','web')),
    push_token     TEXT NOT NULL,
    activo         BOOLEAN NOT NULL DEFAULT TRUE,
    ultimo_uso     TIMESTAMPTZ,
    revocado_en    TIMESTAMPTZ,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_dispositivo_token UNIQUE (plataforma, push_token)
);
CREATE INDEX ix_dispositivo_usuario ON central.dispositivo(usuario_id);

CREATE TABLE central.parametro_config (
    param_id   BIGSERIAL PRIMARY KEY,
    org_id     BIGINT REFERENCES central.organizacion(org_id),
    clave      TEXT NOT NULL,
    valor      TEXT NOT NULL,
    tipo_valor TEXT NOT NULL CONSTRAINT ck_parametro_tipo CHECK (tipo_valor IN ('string','int','decimal','bool','json')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_parametro_clave UNIQUE NULLS NOT DISTINCT (org_id, clave)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.parametro_config
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE central.usuario_evento (
    evento_id   BIGSERIAL PRIMARY KEY,
    usuario_id  BIGINT REFERENCES central.usuario(usuario_id),
    tipo        TEXT NOT NULL,
    descripcion TEXT,
    ip          INET,
    user_agent  TEXT,
    creado_en   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_usuario_evento_usuario ON central.usuario_evento(usuario_id, creado_en DESC);

CREATE TABLE central.audit_log (
    audit_id      BIGSERIAL PRIMARY KEY,
    org_id        BIGINT REFERENCES central.organizacion(org_id),
    usuario_id    BIGINT REFERENCES central.usuario(usuario_id),
    entidad       TEXT NOT NULL,   -- esquema.tabla
    entidad_id    BIGINT,
    accion        TEXT NOT NULL CONSTRAINT ck_audit_accion CHECK (accion IN ('insert','update','delete','login','logout','otro')),
    datos_antes   JSONB,
    datos_despues JSONB,
    ip            INET,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_audit_org_fecha ON central.audit_log(org_id, created_at DESC);
CREATE INDEX ix_audit_entidad   ON central.audit_log(entidad, entidad_id);

-- Auditoría de identidad: quién creó o cambió organizaciones, usuarios, roles y permisos.
-- Auditoría automática. Se engancha a las tablas sensibles al final del archivo:
--   CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON <tabla>
--       FOR EACH ROW EXECUTE FUNCTION central.trg_auditar('<columna pk>');
-- Guarda la fila antes y después, sin secretos, con la organización y el usuario del contexto.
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
    v_id := (v_fila ->> TG_ARGV[0])::bigint;
    INSERT INTO central.audit_log(org_id, usuario_id, entidad, entidad_id, accion, datos_antes, datos_despues)
    VALUES (coalesce((v_fila ->> 'org_id')::bigint, CASE WHEN TG_TABLE_NAME = 'organizacion' THEN v_id END),
            -- solo si el usuario del contexto existe: la auditoría nunca debe tumbar la operación
            (SELECT usuario_id FROM central.usuario WHERE usuario_id = app.usuario_actual()),
            TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME, v_id, lower(TG_OP), v_antes, v_despues);
    RETURN NULL;
END;
$$;

DO $$
DECLARE t record;
BEGIN
    FOR t IN SELECT * FROM (VALUES
        ('central','organizacion','org_id'), ('central','usuario','usuario_id'), ('central','credencial','credencial_id'),
        ('central','rol','rol_id'), ('central','rol_permiso','rol_permiso_id'), ('central','usuario_rol','usuario_rol_id'),
        ('central','parametro_config','param_id')
    ) AS v(esquema, tabla, pk)
    LOOP
        EXECUTE format('CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON %I.%I FOR EACH ROW EXECUTE FUNCTION central.trg_auditar(%L)',
                       t.esquema, t.tabla, t.pk);
    END LOOP;
END $$;

-- =====================================================================
-- MÓDULO OAUTH
-- =====================================================================

CREATE TABLE oauth.credencial_cliente (
    cliente_id         BIGSERIAL PRIMARY KEY,
    client_id          TEXT NOT NULL,
    client_secret_hash TEXT NOT NULL,
    nombre             TEXT NOT NULL,
    grant_types        TEXT[] NOT NULL DEFAULT '{authorization_code,refresh_token}',
    scopes             TEXT[] NOT NULL DEFAULT '{}',
    estado             TEXT NOT NULL DEFAULT 'activo'
                            CONSTRAINT ck_credencial_cliente_estado CHECK (estado IN ('activo','revocado')),
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_credencial_cliente_client_id UNIQUE (client_id)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON oauth.credencial_cliente
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE oauth.refresh_token (
    token_id    BIGSERIAL PRIMARY KEY,
    cliente_id  BIGINT NOT NULL REFERENCES oauth.credencial_cliente(cliente_id),
    usuario_id  BIGINT NOT NULL REFERENCES central.usuario(usuario_id),
    valor_hash  TEXT NOT NULL,
    scopes      TEXT[] NOT NULL DEFAULT '{}',
    expira_en   TIMESTAMPTZ NOT NULL,
    revocado    BOOLEAN NOT NULL DEFAULT FALSE,
    revocado_en TIMESTAMPTZ,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_refresh_token_valor UNIQUE (cliente_id, valor_hash)
);
CREATE INDEX ix_refresh_expira ON oauth.refresh_token(expira_en) WHERE revocado = FALSE;

CREATE TABLE oauth.token_revocado (
    jti        TEXT PRIMARY KEY,
    usuario_id BIGINT NOT NULL REFERENCES central.usuario(usuario_id),
    motivo     TEXT,
    expira_en  TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_token_revocado_expira ON oauth.token_revocado(expira_en);


-- =====================================================================
-- Índices de claves foráneas
-- =====================================================================
DO $$
DECLARE k record;
BEGIN
    FOR k IN
        SELECT c.conrelid::regclass AS tabla, a.attname AS columna, cl.relname
        FROM pg_constraint c JOIN pg_class cl ON cl.oid = c.conrelid
        JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
        WHERE c.contype = 'f' AND array_length(c.conkey, 1) = 1
          AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = c.conrelid AND i.indkey[0] = c.conkey[1])
    LOOP
        EXECUTE format('CREATE INDEX %I ON %s (%I)', 'ix_' || k.relname || '_' || k.columna, k.tabla, k.columna);
    END LOOP;
END $$;

-- =====================================================================
-- Notas
-- 1. RLS: rls_central.sql. El login lo hacen las funciones app.login_buscar,
--    app.refresh_buscar y app.cliente_oauth_buscar definidas allí.
-- 2. Cada sistema replica organizacion y usuario en su propio esquema registry.
--    Al crear o modificar aquí, el backend actualiza las réplicas en la misma operación.
-- =====================================================================

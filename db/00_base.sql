-- Base mínima para el módulo FLOTA (extraída de ddl_completo.sql v3.1).
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS citext;
CREATE EXTENSION IF NOT EXISTS btree_gist;
SET timezone TO 'America/Guayaquil';
CREATE SCHEMA IF NOT EXISTS registry;
CREATE SCHEMA IF NOT EXISTS comun;
CREATE SCHEMA IF NOT EXISTS clientes;
CREATE SCHEMA IF NOT EXISTS inventario;
CREATE SCHEMA IF NOT EXISTS flota;
CREATE SCHEMA IF NOT EXISTS app;
-- Contexto de la petición. El backend lo declara al empezar cada transacción:
--   SELECT set_config('app.org_id', '5', true), set_config('app.usuario_id', '42', true);
CREATE OR REPLACE FUNCTION app.org_actual() RETURNS bigint
LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT nullif(current_setting('app.org_id', true), '')::bigint
$$;
CREATE OR REPLACE FUNCTION app.usuario_actual() RETURNS bigint
LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT nullif(current_setting('app.usuario_id', true), '')::bigint
$$;

-- Lee la réplica registry.organizacion. SECURITY DEFINER para no quedar atrapada en su
-- propia política RLS; plpgsql porque la tabla se crea más abajo.
CREATE OR REPLACE FUNCTION app.es_plataforma() RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1 FROM registry.organizacion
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
-- REGISTRY — réplica local de la base central (serlogin_central)
-- Entre bases no hay claves foráneas. Estas dos tablas copian lo mínimo de
-- central.organizacion y central.usuario para que el negocio pueda apuntarles
-- con FK y para que RLS sepa quién es la plataforma. Los ids son los mismos
-- que en la base central y NO se generan aquí: los pone el backend al replicar,
-- =====================================================================

CREATE TABLE registry.organizacion (
    org_id          BIGINT PRIMARY KEY,   -- = central.organizacion.org_id
    slug            CITEXT NOT NULL,
    nombre          TEXT   NOT NULL,
    tipo            TEXT   NOT NULL CONSTRAINT ck_registry_org_tipo CHECK (tipo IN ('serlogin','segurimax','cliente')),
    estado          TEXT   NOT NULL CONSTRAINT ck_registry_org_estado CHECK (estado IN ('activa','suspendida','baja')),
    deleted_at      TIMESTAMPTZ,
    sincronizado_en TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX uq_registry_org_slug ON registry.organizacion(slug) WHERE deleted_at IS NULL;

CREATE TABLE registry.usuario (
    usuario_id      BIGINT PRIMARY KEY,   -- = central.usuario.usuario_id
    org_id          BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    nombres         TEXT   NOT NULL,
    email           CITEXT NOT NULL,
    estado          TEXT   NOT NULL CONSTRAINT ck_registry_usuario_estado CHECK (estado IN ('activo','inactivo','bloqueado')),
    deleted_at      TIMESTAMPTZ,
    sincronizado_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_registry_usuario_org_pk UNIQUE (org_id, usuario_id)
);
CREATE INDEX ix_registry_usuario_org ON registry.usuario(org_id);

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
CREATE SCHEMA IF NOT EXISTS ordenes;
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
-- REGISTRY — organizaciones y usuarios (versión mínima)
-- En el sistema completo estas tablas las administra otro servicio. Aquí solo
-- existen para que las claves foráneas de flota (org_id, usuarios) carguen.
-- Los ids los pone quien inserta; no se generan automáticamente.
-- =====================================================================

CREATE TABLE registry.organizacion (
    org_id          BIGINT PRIMARY KEY,
    slug            CITEXT NOT NULL,
    nombre          TEXT   NOT NULL,
    tipo            TEXT   NOT NULL CONSTRAINT ck_registry_org_tipo CHECK (tipo IN ('serlogin','segurimax','cliente')),
    estado          TEXT   NOT NULL CONSTRAINT ck_registry_org_estado CHECK (estado IN ('activa','suspendida','baja')),
    deleted_at      TIMESTAMPTZ,
    sincronizado_en TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX uq_registry_org_slug ON registry.organizacion(slug) WHERE deleted_at IS NULL;

CREATE TABLE registry.usuario (
    usuario_id      BIGINT PRIMARY KEY,
    org_id          BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    nombres         TEXT   NOT NULL,
    email           CITEXT NOT NULL,
    estado          TEXT   NOT NULL CONSTRAINT ck_registry_usuario_estado CHECK (estado IN ('activo','inactivo','bloqueado')),
    deleted_at      TIMESTAMPTZ,
    sincronizado_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_registry_usuario_org_pk UNIQUE (org_id, usuario_id)
);
CREATE INDEX ix_registry_usuario_org ON registry.usuario(org_id);

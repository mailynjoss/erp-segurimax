-- ============================================================
-- 001_schemas.sql
-- Crea los 4 schemas del ERP SERLOGIN + función de timestamp
-- ============================================================

CREATE SCHEMA IF NOT EXISTS central;
CREATE SCHEMA IF NOT EXISTS oauth;
CREATE SCHEMA IF NOT EXISTS inventario;
CREATE SCHEMA IF NOT EXISTS flota;

COMMENT ON SCHEMA central IS
    'Identidad de usuarios, organizaciones (cooperativas/bancos), RBAC dinámico y catálogo de módulos del ERP.';
COMMENT ON SCHEMA oauth IS
    'Estado de runtime OAuth2: credenciales de cliente, refresh tokens, lista negra de JWT.';
COMMENT ON SCHEMA inventario IS
    'Módulo de inventario: productos, stock, kardex (append-only), compras, traslados, órdenes de trabajo.';
COMMENT ON SCHEMA flota IS
    'Módulo de flota: vehículos, agencias y asignaciones (append-only).';

-- ------------------------------------------------------------
-- Función genérica de "última modificación" (reutilizada por
-- todas las tablas que tienen columna actualizado_en)
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION central.f_actualizar_timestamp()
RETURNS TRIGGER AS $$
BEGIN
    NEW.actualizado_en := now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION central.f_actualizar_timestamp() IS
    'Trigger BEFORE UPDATE: fija NEW.actualizado_en = now().';

-- ------------------------------------------------------------
-- Tabla de control de migraciones (en public para que exista
-- antes de que se creen los schemas de negocio)
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.migration_log (
    id          SERIAL PRIMARY KEY,
    filename    TEXT NOT NULL UNIQUE,
    applied_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE public.migration_log IS
    'Registro de migraciones SQL aplicadas. Nunca borrar filas.';

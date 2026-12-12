-- Reversa de V001: borra por completo los esquemas de CENTRAL. DESTRUCTIVA: se pierden todos los datos de identidad.
-- migrar.js solo la ejecuta con --incluir-base. El rol central_api es del servidor, no de la base: no se borra.
DROP SCHEMA IF EXISTS oauth   CASCADE;
DROP SCHEMA IF EXISTS central CASCADE;
DROP SCHEMA IF EXISTS app     CASCADE;
DROP FUNCTION IF EXISTS public.trg_set_updated_at();

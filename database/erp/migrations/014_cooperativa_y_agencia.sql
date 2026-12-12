-- ============================================================
-- 014_cooperativa_y_agencia.sql
-- Decisión del 26/11/2026: una cooperativa es una organización de tipo 'cliente' y sus agencias le pertenecen.
--   * registry.v_cooperativa: una sola definición de "cooperativa" (Calceta, Chone, 15 de Abril…)
--     para que la API y los reportes no repitan el filtro. Sin SERLOGIN ni Segurimax.
--   * flota.agencia solo admite organizaciones de tipo 'cliente': SERLOGIN no es una cooperativa y no
--     tiene agencias; para crearlas debe indicar en cuál de sus cooperativas cliente.
-- Para bases con la migración 013; el DDL 3.3 ya nace así.
-- ============================================================

-- ── Cooperativas ───────────────────────────────────────────────────────
-- security_invoker: corre con los permisos de quien consulta, así que la política de registry.organizacion
-- se aplica sola (una cooperativa se ve a sí misma; SERLOGIN las ve todas).
CREATE VIEW registry.v_cooperativa WITH (security_invoker = true) AS
SELECT org_id, slug, nombre, estado
FROM registry.organizacion
WHERE tipo = 'cliente' AND deleted_at IS NULL;

-- ── Agencias solo de cooperativas ──────────────────────────────────────
-- SECURITY DEFINER: lee registry.organizacion sin quedar atrapada en su RLS (una cooperativa no ve a las demás,
-- pero el control debe ser el mismo para todos). Su dueño debe ser superusuario o BYPASSRLS, como app.es_plataforma().
CREATE OR REPLACE FUNCTION flota.trg_agencia_en_cooperativa() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    -- Un cambio que no toca la cooperativa (nombre, dirección, activo) no se vuelve a validar.
    IF TG_OP = 'UPDATE' AND NEW.org_id = OLD.org_id THEN
        RETURN NEW;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM registry.organizacion
                   WHERE org_id = NEW.org_id AND tipo = 'cliente' AND deleted_at IS NULL) THEN
        RAISE EXCEPTION 'Las agencias son de una cooperativa cliente: la organización % no lo es', NEW.org_id;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER agencia_en_cooperativa BEFORE INSERT OR UPDATE OF org_id ON flota.agencia
    FOR EACH ROW EXECUTE FUNCTION flota.trg_agencia_en_cooperativa();

-- Si ya hay agencias de una organización que no es cooperativa, el trigger no las rechaza (solo controla lo nuevo):
-- revíselas con esta consulta antes de seguir.
--   SELECT a.agencia_id, a.org_id, a.nombre FROM flota.agencia a
--   JOIN registry.organizacion o ON o.org_id = a.org_id WHERE o.tipo <> 'cliente';

-- V011 — Roles de la Fase 1 (requerimientos del 8/12/2026): Oficial de monitoreo (de SERLOGIN), Técnico y Vendedor (globales).
--   * Oficial de monitoreo: consulta motos, cooperativas e historial (solo lectura de flota y órdenes, y reportes).
--   * Técnico: crea y completa órdenes de trabajo y recibe la maleta de repuestos.
--   * Vendedor: maneja el inventario (productos, compras, movimientos y kárdex).
-- El Administrador ya existe y recibe todos los permisos. Es repetible; en una base vacía no hace nada
-- (el seed 001_central trae estos roles).
CREATE TEMP TABLE rol_fase1_permiso ON COMMIT DROP AS
SELECT * FROM (VALUES
    ('Oficial de monitoreo', 'flota.vehiculos:leer'), ('Oficial de monitoreo', 'flota.cooperativas:leer'),
    ('Oficial de monitoreo', 'flota.agencias:leer'), ('Oficial de monitoreo', 'flota.asignaciones:leer'),
    ('Oficial de monitoreo', 'flota.traslados:leer'), ('Oficial de monitoreo', 'inventario.ordenes:leer'),
    ('Oficial de monitoreo', 'reportes:leer'),
    ('Técnico', 'inventario.ordenes:leer'), ('Técnico', 'inventario.ordenes:crear'), ('Técnico', 'inventario.ordenes:actualizar'),
    ('Técnico', 'inventario.productos:leer'), ('Técnico', 'inventario.traslados:leer'), ('Técnico', 'flota.vehiculos:leer'),
    ('Vendedor', 'inventario.productos:leer'), ('Vendedor', 'inventario.productos:crear'), ('Vendedor', 'inventario.productos:actualizar'),
    ('Vendedor', 'inventario.compras:leer'), ('Vendedor', 'inventario.compras:crear'),
    ('Vendedor', 'inventario.kardex:leer'), ('Vendedor', 'inventario.kardex:exportar'),
    ('Vendedor', 'inventario.traslados:leer'), ('Vendedor', 'inventario.traslados:crear'),
    ('Vendedor', 'reportes:leer'), ('Vendedor', 'reportes:exportar')
) AS v(rol, permiso);

-- Oficial de monitoreo es de SERLOGIN; Técnico y Vendedor son globales (org_id vacío): cada cooperativa tiene su
-- propio taller e inventario y se los asigna a su gente.
INSERT INTO central.rol (org_id, app_id, nombre, descripcion)
SELECT CASE WHEN v.nombre = 'Oficial de monitoreo' THEN o.org_id END, a.app_id, v.nombre, v.descripcion
FROM central.organizacion o CROSS JOIN central.aplicacion a CROSS JOIN (VALUES
    ('Oficial de monitoreo', 'Consulta motos, cooperativas, asignaciones, traslados, órdenes e historial; no cambia nada.'),
    ('Técnico',              'Crea y completa órdenes de trabajo; recibe los repuestos de su maleta.'),
    ('Vendedor',             'Maneja el inventario: productos, compras, ingresos, egresos y traslados.')) AS v(nombre, descripcion)
WHERE o.slug = 'serlogin' AND a.codigo = 'serlogin-erp'
  AND NOT EXISTS (SELECT 1 FROM central.rol r WHERE r.app_id = a.app_id AND r.nombre = v.nombre
                  AND r.org_id IS NOT DISTINCT FROM CASE WHEN v.nombre = 'Oficial de monitoreo' THEN o.org_id END);

INSERT INTO central.rol_permiso (rol_id, permiso_id, app_id)
SELECT r.rol_id, p.permiso_id, r.app_id
FROM rol_fase1_permiso g
JOIN central.rol r ON r.nombre = g.rol
 AND r.org_id IS NOT DISTINCT FROM CASE WHEN g.rol = 'Oficial de monitoreo'
                                        THEN (SELECT org_id FROM central.organizacion WHERE slug = 'serlogin') END
JOIN central.permiso p ON p.app_id = r.app_id AND p.codigo = g.permiso
WHERE NOT EXISTS (SELECT 1 FROM central.rol_permiso x WHERE x.rol_id = r.rol_id AND x.permiso_id = p.permiso_id AND x.vigente_hasta IS NULL);

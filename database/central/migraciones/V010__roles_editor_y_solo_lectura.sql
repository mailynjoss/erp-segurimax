-- V010 — Roles «Solo lectura» y «Editor» para quienes consultan la flota de una cooperativa, y permisos de flota que faltaban.
--   * Submódulos flota.cooperativas, flota.agencias y flota.traslados, con sus permisos; y flota.vehiculos:eliminar (la baja).
--   * Roles globales (sirven a cualquier cooperativa): Solo lectura consulta; Editor además corrige datos, nunca registra, traslada ni da de baja.
--   * Administrador y Supervisor de SERLOGIN reciben los permisos nuevos.
-- Es repetible: no duplica lo que ya existe. En una base vacía no hace nada (el seed 001_central ya trae todo esto).
CREATE TEMP TABLE nuevo_modulo ON COMMIT DROP AS
SELECT * FROM (VALUES
    ('flota.cooperativas', 'Cooperativas'),
    ('flota.agencias',     'Agencias'),
    ('flota.traslados',    'Traslados de vehículos')
) AS v(codigo, nombre);

INSERT INTO central.modulo (app_id, modulo_padre_id, codigo, nombre)
SELECT p.app_id, p.modulo_id, n.codigo, n.nombre
FROM nuevo_modulo n JOIN central.modulo p ON p.codigo = 'flota'
WHERE NOT EXISTS (SELECT 1 FROM central.modulo m WHERE m.codigo = n.codigo);

CREATE TEMP TABLE nuevo_permiso ON COMMIT DROP AS
SELECT * FROM (VALUES
    ('flota.cooperativas', 'leer'), ('flota.cooperativas', 'crear'), ('flota.cooperativas', 'actualizar'),
    ('flota.agencias',     'leer'), ('flota.agencias',     'crear'), ('flota.agencias',     'actualizar'),
    ('flota.traslados',    'leer'), ('flota.traslados',    'crear'),
    ('flota.vehiculos',    'eliminar')
) AS v(modulo, accion);

INSERT INTO central.accion (modulo_id, codigo, nombre)
SELECT m.modulo_id, n.accion,
       CASE n.accion WHEN 'leer' THEN 'Consultar registros' WHEN 'crear' THEN 'Crear registros'
                     WHEN 'actualizar' THEN 'Modificar registros' WHEN 'eliminar' THEN 'Eliminar o dar de baja' END
FROM nuevo_permiso n JOIN central.modulo m ON m.codigo = n.modulo
WHERE NOT EXISTS (SELECT 1 FROM central.accion a WHERE a.modulo_id = m.modulo_id AND a.codigo = n.accion);

INSERT INTO central.permiso (modulo_id, accion_id, codigo, descripcion)
SELECT m.modulo_id, a.accion_id, m.codigo || ':' || a.codigo, m.nombre || ' — ' || a.nombre
FROM nuevo_permiso n
JOIN central.modulo m ON m.codigo = n.modulo
JOIN central.accion a ON a.modulo_id = m.modulo_id AND a.codigo = n.accion
WHERE NOT EXISTS (SELECT 1 FROM central.permiso p WHERE p.codigo = m.codigo || ':' || a.codigo);

-- Los roles de SERLOGIN que ya existen reciben lo nuevo (el Supervisor, como siempre, todo menos roles y organizaciones).
INSERT INTO central.rol_permiso (rol_id, permiso_id, app_id)
SELECT r.rol_id, p.permiso_id, r.app_id
FROM central.rol r
JOIN central.organizacion o ON o.org_id = r.org_id AND o.slug = 'serlogin'
JOIN central.permiso p ON p.app_id = r.app_id AND p.codigo IN (SELECT modulo || ':' || accion FROM nuevo_permiso)
WHERE r.nombre IN ('Administrador', 'Supervisor')
  AND NOT EXISTS (SELECT 1 FROM central.rol_permiso x WHERE x.rol_id = r.rol_id AND x.permiso_id = p.permiso_id AND x.vigente_hasta IS NULL);

-- Roles globales (org_id vacío): se le asignan al usuario de cualquier organización.
INSERT INTO central.rol (org_id, app_id, nombre, descripcion)
SELECT NULL, a.app_id, v.nombre, v.descripcion
FROM central.aplicacion a CROSS JOIN (VALUES
    ('Solo lectura', 'Consulta la flota de su cooperativa y sus reportes; no cambia nada.'),
    ('Editor',       'Consulta y corrige datos de la flota de su cooperativa; no registra, traslada ni da de baja vehículos.')) AS v(nombre, descripcion)
WHERE a.codigo = 'serlogin-erp'
  AND NOT EXISTS (SELECT 1 FROM central.rol r WHERE r.org_id IS NULL AND r.app_id = a.app_id AND r.nombre = v.nombre);

CREATE TEMP TABLE rol_global_permiso ON COMMIT DROP AS
SELECT * FROM (VALUES
    ('Solo lectura', 'flota.cooperativas:leer'), ('Solo lectura', 'flota.agencias:leer'), ('Solo lectura', 'flota.vehiculos:leer'),
    ('Solo lectura', 'flota.asignaciones:leer'), ('Solo lectura', 'flota.traslados:leer'), ('Solo lectura', 'reportes:leer'),
    ('Editor', 'flota.cooperativas:leer'), ('Editor', 'flota.agencias:leer'), ('Editor', 'flota.vehiculos:leer'),
    ('Editor', 'flota.asignaciones:leer'), ('Editor', 'flota.traslados:leer'), ('Editor', 'reportes:leer'),
    ('Editor', 'flota.cooperativas:actualizar'), ('Editor', 'flota.agencias:crear'), ('Editor', 'flota.agencias:actualizar'),
    ('Editor', 'flota.vehiculos:actualizar'), ('Editor', 'flota.asignaciones:crear'), ('Editor', 'reportes:exportar')
) AS v(rol, permiso);

INSERT INTO central.rol_permiso (rol_id, permiso_id, app_id)
SELECT r.rol_id, p.permiso_id, r.app_id
FROM rol_global_permiso g
JOIN central.rol r ON r.org_id IS NULL AND r.nombre = g.rol
JOIN central.aplicacion a ON a.app_id = r.app_id AND a.codigo = 'serlogin-erp'
JOIN central.permiso p ON p.app_id = r.app_id AND p.codigo = g.permiso
WHERE NOT EXISTS (SELECT 1 FROM central.rol_permiso x WHERE x.rol_id = r.rol_id AND x.permiso_id = p.permiso_id AND x.vigente_hasta IS NULL);

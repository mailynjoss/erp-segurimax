-- ============================================================
-- 001_central.seed.sql
-- Datos iniciales del schema central:
--   - Organización SERLOGIN (plataforma)
--   - Módulos y acciones del ERP
--   - Permisos (generados por trigger)
--   - Roles iniciales para SERLOGIN
--   - Usuario admin
-- ============================================================

-- ── Organización raíz: SERLOGIN S.A.S. ───────────────────────

INSERT INTO central.organizacion (slug, nombre, ruc, tipo, contacto, estado) VALUES
    ('serlogin', 'SERLOGIN S.A.S.', '1391936072001', 'plataforma', 'admin@serlogin.com', 'activo');

-- org_id = 1 (GENERATED ALWAYS AS IDENTITY comienza en 1)

-- ── Acciones posibles ─────────────────────────────────────────

INSERT INTO central.accion (codigo, descripcion) VALUES
    ('leer',      'Consultar registros'),
    ('crear',     'Crear nuevos registros'),
    ('actualizar','Modificar registros existentes'),
    ('eliminar',  'Eliminar o dar de baja registros'),
    ('exportar',  'Exportar datos a PDF o Excel'),
    ('aprobar',   'Aprobar o rechazar solicitudes');

-- ── Módulos del ERP ───────────────────────────────────────────
-- Nivel 0 = raíz; nivel 1 = sub-módulo (calculado por parent_id)

INSERT INTO central.modulo (codigo, nombre, descripcion, orden) VALUES
    ('inventario',          'Inventario',         'Gestión de productos y stock',              1),
    ('flota',               'Flota',              'Gestión de vehículos y asignaciones',       2),
    ('central',             'Administración',     'Usuarios, roles y organizaciones',          3),
    ('reportes',            'Reportes',           'Kardex, historial y exportaciones',         4);

INSERT INTO central.modulo (parent_id, codigo, nombre, descripcion, orden)
SELECT m.modulo_id, v.codigo, v.nombre, v.descripcion, v.orden
FROM central.modulo m
JOIN (VALUES
    ('inventario', 'inventario.compras',   'Compras',          'Facturas de compra de repuestos', 1),
    ('inventario', 'inventario.productos', 'Productos',        'Catálogo de productos e insumos', 2),
    ('inventario', 'inventario.traslados', 'Traslados',        'Traslado entre bodegas',          3),
    ('inventario', 'inventario.ordenes',   'Órdenes Trabajo',  'Órdenes de mantenimiento',        4),
    ('inventario', 'inventario.kardex',    'Kardex',           'Libro de movimientos',            5),
    ('flota',      'flota.vehiculos',      'Vehículos',        'Ficha y estado de vehículos',     1),
    ('flota',      'flota.asignaciones',   'Asignaciones',     'Historial de asignaciones',       2),
    ('central',    'central.usuarios',     'Usuarios',         'Gestión de usuarios del sistema', 1),
    ('central',    'central.roles',        'Roles',            'Roles y permisos por organización',2),
    ('central',    'central.orgs',         'Organizaciones',   'Cooperativas y bancos clientes',  3)
) AS v(parent_codigo, codigo, nombre, descripcion, orden)
    ON v.parent_codigo = m.codigo;

-- ── Permisos (trigger f_calcular_codigo_permiso auto-genera el código) ──

INSERT INTO central.permiso (modulo_id, accion_id, descripcion)
SELECT m.modulo_id, a.accion_id, m.nombre || ' — ' || a.descripcion
FROM central.modulo m
JOIN (VALUES
    ('inventario.compras',   'leer'),
    ('inventario.compras',   'crear'),
    ('inventario.compras',   'aprobar'),
    ('inventario.productos', 'leer'),
    ('inventario.productos', 'crear'),
    ('inventario.productos', 'actualizar'),
    ('inventario.traslados', 'leer'),
    ('inventario.traslados', 'crear'),
    ('inventario.ordenes',   'leer'),
    ('inventario.ordenes',   'crear'),
    ('inventario.ordenes',   'actualizar'),
    ('inventario.ordenes',   'aprobar'),
    ('inventario.ordenes',   'exportar'),
    ('inventario.kardex',    'leer'),
    ('inventario.kardex',    'exportar'),
    ('flota.vehiculos',      'leer'),
    ('flota.vehiculos',      'crear'),
    ('flota.vehiculos',      'actualizar'),
    ('flota.asignaciones',   'leer'),
    ('flota.asignaciones',   'crear'),
    ('central.usuarios',     'leer'),
    ('central.usuarios',     'crear'),
    ('central.usuarios',     'actualizar'),
    ('central.roles',        'leer'),
    ('central.roles',        'crear'),
    ('central.roles',        'actualizar'),
    ('central.orgs',         'leer'),
    ('central.orgs',         'crear'),
    ('central.orgs',         'actualizar'),
    ('reportes',             'leer'),
    ('reportes',             'exportar')
) AS v(modulo_codigo, accion_codigo)
    ON v.modulo_codigo = m.codigo
JOIN central.accion a ON a.codigo = v.accion_codigo;

-- ── Roles iniciales para SERLOGIN (org_id = 1) ───────────────

INSERT INTO central.rol (org_id, codigo, nombre, descripcion) VALUES
    (1, 'admin',      'Administrador', 'Acceso total al sistema. Emite documentos y configura parámetros.'),
    (1, 'supervisor', 'Supervisor',    'Aprueba movimientos, controla estados y puede bajar urgencia de novedades.'),
    (1, 'bodega',     'Bodega',        'Registra ingresos y egresos de stock. Sin acceso a administración.'),
    (1, 'operador',   'Operador',      'Transcribe y crea OT, compras y traslados. Sin aprobación.');

-- Rol ADMIN: todos los permisos
INSERT INTO central.rol_permiso (rol_id, permiso_id)
SELECT r.rol_id, p.permiso_id
FROM central.rol r
CROSS JOIN central.permiso p
WHERE r.org_id = 1 AND r.codigo = 'admin' AND p.estado = 'activo';

-- Rol SUPERVISOR: todo excepto central.roles.crear/actualizar
INSERT INTO central.rol_permiso (rol_id, permiso_id)
SELECT r.rol_id, p.permiso_id
FROM central.rol r
JOIN central.permiso p ON p.estado = 'activo'
WHERE r.org_id = 1 AND r.codigo = 'supervisor'
  AND p.codigo NOT IN ('central.roles.crear', 'central.roles.actualizar',
                        'central.orgs.crear', 'central.orgs.actualizar');

-- Rol BODEGA: inventario (sin aprobar compras) + flota leer
INSERT INTO central.rol_permiso (rol_id, permiso_id)
SELECT r.rol_id, p.permiso_id
FROM central.rol r
JOIN central.permiso p ON p.estado = 'activo'
WHERE r.org_id = 1 AND r.codigo = 'bodega'
  AND p.codigo IN (
    'inventario.compras.leer', 'inventario.compras.crear',
    'inventario.productos.leer',
    'inventario.traslados.leer', 'inventario.traslados.crear',
    'inventario.ordenes.leer', 'inventario.ordenes.crear',
    'inventario.kardex.leer', 'inventario.kardex.exportar',
    'flota.vehiculos.leer', 'flota.asignaciones.leer',
    'reportes.leer', 'reportes.exportar'
  );

-- Rol OPERADOR: leer y crear, sin aprobar ni exportar ni administrar
INSERT INTO central.rol_permiso (rol_id, permiso_id)
SELECT r.rol_id, p.permiso_id
FROM central.rol r
JOIN central.permiso p ON p.estado = 'activo'
WHERE r.org_id = 1 AND r.codigo = 'operador'
  AND p.codigo IN (
    'inventario.compras.leer', 'inventario.compras.crear',
    'inventario.productos.leer',
    'inventario.traslados.leer', 'inventario.traslados.crear',
    'inventario.ordenes.leer', 'inventario.ordenes.crear', 'inventario.ordenes.actualizar',
    'inventario.kardex.leer',
    'flota.vehiculos.leer', 'flota.asignaciones.leer',
    'reportes.leer'
  );

-- ── Usuario administrador inicial ─────────────────────────────
-- Password: Serlogin2026!  (hash bcrypt pre-generado con factor 12)
-- CAMBIAR EN PRIMER LOGIN (debe_cambiar = true)

INSERT INTO central.usuario (org_id, tipo_documento, documento, nombres, apellidos, email, estado)
VALUES (1, 'ruc', '1391936072001', 'Administrador', 'SERLOGIN', 'admin@serlogin.com', 'activo');

INSERT INTO central.credencial (usuario_id, password_hash, debe_cambiar)
SELECT usuario_id,
       '$2a$12$WKJYp.0guvlZK7/yDmQJx.1hJT8J8rvAfaMBFE.vLUKRLIqhgETlK',
       true
FROM central.usuario WHERE email = 'admin@serlogin.com';

INSERT INTO central.usuario_rol (usuario_id, rol_id)
SELECT u.usuario_id, r.rol_id
FROM central.usuario u
JOIN central.rol r ON r.org_id = 1 AND r.codigo = 'admin'
WHERE u.email = 'admin@serlogin.com';

-- =====================================================================
-- 001_central.seed.sql — datos iniciales de serlogin_central (DDL v3.1)
--   * organización de la plataforma (SERLOGIN)
--   * módulos, acciones y permisos del ERP
--   * roles iniciales de SERLOGIN y sus permisos
--   * usuario administrador
--
-- Se carga DESPUÉS de ddl_central.sql y rls_central.sql, como superusuario
-- (el superusuario se salta RLS; la auditoría registra cada alta):
--   npm run seed:central
--   o:  docker exec -i serlogin_db psql -U postgres -d serlogin_central < central/seeds/001_central.seed.sql
-- Se corre UNA vez sobre una base vacía: si algo falla, no queda nada a medias.
-- =====================================================================

BEGIN;

-- ── Organización raíz: la plataforma ───────────────────────────────
INSERT INTO central.organizacion (slug, nombre, ruc, tipo)
VALUES ('serlogin', 'SERLOGIN S.A.S.', '1391936072001', 'serlogin');

-- ── Parámetros globales de CENTRAL ─────────────────────────────────
-- token_acceso_minutos: entre 5 y 15 (la base lo exige). refresh_dias: vida del refresh token rotativo.
-- cache_permisos_segundos: cuánto puede una aplicación guardar los permisos sin volver a preguntar a CENTRAL.
INSERT INTO central.parametro_config (org_id, clave, valor, tipo_valor) VALUES
    (NULL, 'token_acceso_minutos',    '10', 'int'),
    (NULL, 'refresh_dias',            '30', 'int'),
    (NULL, 'cache_permisos_segundos', '60', 'int'),
    (NULL, 'login_intentos_max',      '5',  'int'),
    (NULL, 'login_bloqueo_minutos',   '15', 'int'),
    (NULL, 'clave_largo_minimo',      '10', 'int'),
    (NULL, 'clave_historial',         '5',  'int'),
    (NULL, 'sesion_horas',            '12', 'int');

-- ── Aplicación registrada ──────────────────────────────────────────
-- La aplicación se describe una vez (tipo, responsable, criticidad, estado) y recibe solo los permisos de su
-- propio catálogo. Cada entorno tiene su credencial OAuth con su propio client_id: aquí solo el de desarrollo;
-- pruebas y producción se registran cuando existan.
-- El secreto real se genera al configurar la app: este valor no es un hash válido, no autentica a nadie.
-- Las redirect_uri (solo HTTPS) se registran al configurar la app; mientras estén vacías no se puede usar
-- el flujo de código de autorización.
INSERT INTO central.aplicacion (codigo, nombre, descripcion, tipo, criticidad, estado, area_responsable, contacto_tecnico)
VALUES ('serlogin-erp', 'SERLOGIN ERP', 'Inventario, flota, comercial y administración de las cooperativas clientes',
        'web', 'alta', 'desarrollo', 'TICS', 'admin@serlogin.com');

INSERT INTO oauth.credencial_cliente (app_id, entorno, client_id, client_secret_hash, nombre)
SELECT app_id, 'desarrollo', 'serlogin-erp-desarrollo', '!REGISTRAR_SECRETO_ANTES_DE_USAR', 'SERLOGIN ERP (desarrollo)'
FROM central.aplicacion WHERE codigo = 'serlogin-erp';

-- ── Módulos ────────────────────────────────────────────────────────
-- Dos niveles: el módulo (sin punto) es el que se vende en un plan (comercial.plan_modulo guarda su código) y
-- agrupa a sus submódulos (con punto), sobre los que se piden los permisos. «reportes» no tiene submódulos:
-- sus permisos son directos.
CREATE TEMP TABLE seed_modulo ON COMMIT DROP AS
SELECT * FROM (VALUES
    ('inventario',          'Inventario'),
    ('flota',               'Flota'),
    ('central',             'Administración'),
    ('reportes',            'Reportes'),
    ('inventario.compras',   'Compras'),
    ('inventario.productos', 'Productos'),
    ('inventario.traslados', 'Traslados'),
    ('inventario.ordenes',   'Órdenes de trabajo'),
    ('inventario.kardex',    'Kardex'),
    ('flota.vehiculos',      'Vehículos'),
    ('flota.asignaciones',   'Asignaciones'),
    ('flota.cooperativas',   'Cooperativas'),
    ('flota.agencias',       'Agencias'),
    ('flota.traslados',      'Traslados de vehículos'),
    ('central.usuarios',     'Usuarios'),
    ('central.roles',        'Roles'),
    ('central.orgs',         'Organizaciones')
) AS v(codigo, nombre);

INSERT INTO central.modulo (app_id, codigo, nombre)
SELECT a.app_id, s.codigo, s.nombre
FROM central.aplicacion a, seed_modulo s
WHERE a.codigo = 'serlogin-erp' AND position('.' IN s.codigo) = 0;

INSERT INTO central.modulo (app_id, modulo_padre_id, codigo, nombre)
SELECT r.app_id, r.modulo_id, s.codigo, s.nombre
FROM seed_modulo s JOIN central.modulo r ON r.codigo = split_part(s.codigo, '.', 1)
WHERE position('.' IN s.codigo) > 0;

-- ── Qué se puede hacer sobre cada módulo ───────────────────────────
-- Cada acción pertenece a un módulo; cada permiso es (módulo, acción) y su código —el contrato con las
-- aplicaciones, que no cambia— es módulo:acción (inventario.compras:leer).
CREATE TEMP TABLE seed_permiso ON COMMIT DROP AS
SELECT * FROM (VALUES
    ('inventario.compras',   'leer'),     ('inventario.compras',   'crear'),     ('inventario.compras',   'aprobar'),
    ('inventario.productos', 'leer'),     ('inventario.productos', 'crear'),     ('inventario.productos', 'actualizar'),
    ('inventario.traslados', 'leer'),     ('inventario.traslados', 'crear'),
    ('inventario.ordenes',   'leer'),     ('inventario.ordenes',   'crear'),     ('inventario.ordenes',   'actualizar'),
    ('inventario.ordenes',   'aprobar'),  ('inventario.ordenes',   'exportar'),
    ('inventario.kardex',    'leer'),     ('inventario.kardex',    'exportar'),
    ('flota.vehiculos',      'leer'),     ('flota.vehiculos',      'crear'),     ('flota.vehiculos',      'actualizar'),
    ('flota.vehiculos',      'eliminar'),
    ('flota.asignaciones',   'leer'),     ('flota.asignaciones',   'crear'),
    ('flota.cooperativas',   'leer'),     ('flota.cooperativas',   'crear'),     ('flota.cooperativas',   'actualizar'),
    ('flota.agencias',       'leer'),     ('flota.agencias',       'crear'),     ('flota.agencias',       'actualizar'),
    ('flota.traslados',      'leer'),     ('flota.traslados',      'crear'),
    ('central.usuarios',     'leer'),    ('central.usuarios',     'crear'),     ('central.usuarios',     'actualizar'),
    ('central.roles',        'leer'),     ('central.roles',        'crear'),     ('central.roles',        'actualizar'),
    ('central.orgs',         'leer'),     ('central.orgs',         'crear'),     ('central.orgs',         'actualizar'),
    ('reportes',             'leer'),     ('reportes',             'exportar')
) AS v(modulo, accion);

INSERT INTO central.accion (modulo_id, codigo, nombre)
SELECT m.modulo_id, s.accion,
       CASE s.accion WHEN 'leer' THEN 'Consultar registros' WHEN 'crear' THEN 'Crear registros'
                     WHEN 'actualizar' THEN 'Modificar registros' WHEN 'eliminar' THEN 'Eliminar o dar de baja'
                     WHEN 'exportar' THEN 'Exportar a PDF o Excel' WHEN 'aprobar' THEN 'Aprobar o rechazar' END
FROM seed_permiso s JOIN central.modulo m ON m.codigo = s.modulo;

INSERT INTO central.permiso (modulo_id, accion_id, codigo, descripcion)
SELECT m.modulo_id, a.accion_id, m.codigo || ':' || a.codigo, m.nombre || ' — ' || a.nombre
FROM seed_permiso s
JOIN central.modulo m ON m.codigo = s.modulo
JOIN central.accion a ON a.modulo_id = m.modulo_id AND a.codigo = s.accion;

-- ── Roles de SERLOGIN ──────────────────────────────────────────────
--   Administrador : acceso total; emite documentos y configura parámetros.
--   Supervisor    : aprueba movimientos y controla estados; no administra roles ni organizaciones.
--   Bodega        : registra ingresos y egresos de stock; sin administración.
--   Operador      : crea órdenes, compras y traslados; sin aprobar.
INSERT INTO central.rol (org_id, app_id, nombre, descripcion)
SELECT o.org_id, a.app_id, v.nombre, v.descripcion
FROM central.organizacion o CROSS JOIN central.aplicacion a CROSS JOIN (VALUES
    ('Administrador', 'Acceso total; emite documentos y configura parámetros.'),
    ('Supervisor',    'Aprueba movimientos y controla estados; no administra roles ni organizaciones.'),
    ('Bodega',        'Registra ingresos y egresos de stock; sin administración.'),
    ('Operador',      'Crea órdenes, compras y traslados; sin aprobar.')) AS v(nombre, descripcion)
WHERE o.slug = 'serlogin' AND a.codigo = 'serlogin-erp';

INSERT INTO central.rol_permiso (rol_id, permiso_id, app_id)
SELECT r.rol_id, p.permiso_id, r.app_id
FROM central.rol r JOIN central.organizacion o ON o.org_id = r.org_id AND o.slug = 'serlogin'
CROSS JOIN central.permiso p
WHERE r.nombre = 'Administrador';

INSERT INTO central.rol_permiso (rol_id, permiso_id, app_id)
SELECT r.rol_id, p.permiso_id, r.app_id
FROM central.rol r JOIN central.organizacion o ON o.org_id = r.org_id AND o.slug = 'serlogin'
CROSS JOIN central.permiso p
WHERE r.nombre = 'Supervisor'
  AND p.codigo NOT IN ('central.roles:crear', 'central.roles:actualizar', 'central.orgs:crear', 'central.orgs:actualizar');

INSERT INTO central.rol_permiso (rol_id, permiso_id, app_id)
SELECT r.rol_id, p.permiso_id, r.app_id
FROM central.rol r JOIN central.organizacion o ON o.org_id = r.org_id AND o.slug = 'serlogin'
JOIN central.permiso p ON p.codigo IN (
    'inventario.compras:leer', 'inventario.compras:crear', 'inventario.productos:leer',
    'inventario.traslados:leer', 'inventario.traslados:crear', 'inventario.ordenes:leer', 'inventario.ordenes:crear',
    'inventario.kardex:leer', 'inventario.kardex:exportar', 'flota.vehiculos:leer', 'flota.asignaciones:leer',
    'reportes:leer', 'reportes:exportar')
WHERE r.nombre = 'Bodega';

INSERT INTO central.rol_permiso (rol_id, permiso_id, app_id)
SELECT r.rol_id, p.permiso_id, r.app_id
FROM central.rol r JOIN central.organizacion o ON o.org_id = r.org_id AND o.slug = 'serlogin'
JOIN central.permiso p ON p.codigo IN (
    'inventario.compras:leer', 'inventario.compras:crear', 'inventario.productos:leer',
    'inventario.traslados:leer', 'inventario.traslados:crear',
    'inventario.ordenes:leer', 'inventario.ordenes:crear', 'inventario.ordenes:actualizar',
    'inventario.kardex:leer', 'flota.vehiculos:leer', 'flota.asignaciones:leer', 'reportes:leer')
WHERE r.nombre = 'Operador';

-- ── Roles globales para quienes consultan la flota de una cooperativa ──
-- Sin organización (org_id vacío): se le asignan al usuario de cualquier organización. Los permisos siguen siendo
-- los de su aplicación; la cooperativa de cada usuario la limita la seguridad por fila, no el rol.
--   Solo lectura : consulta la flota y sus reportes.
--   Editor       : además corrige datos; nunca registra, traslada ni da de baja vehículos (eso es solo de SERLOGIN).
INSERT INTO central.rol (org_id, app_id, nombre, descripcion)
SELECT NULL, a.app_id, v.nombre, v.descripcion
FROM central.aplicacion a CROSS JOIN (VALUES
    ('Solo lectura', 'Consulta la flota de su cooperativa y sus reportes; no cambia nada.'),
    ('Editor',       'Consulta y corrige datos de la flota de su cooperativa; no registra, traslada ni da de baja vehículos.')) AS v(nombre, descripcion)
WHERE a.codigo = 'serlogin-erp';

INSERT INTO central.rol_permiso (rol_id, permiso_id, app_id)
SELECT r.rol_id, p.permiso_id, r.app_id
FROM central.rol r
JOIN central.permiso p ON p.codigo IN (
    'flota.cooperativas:leer', 'flota.agencias:leer', 'flota.vehiculos:leer', 'flota.asignaciones:leer',
    'flota.traslados:leer', 'reportes:leer')
WHERE r.org_id IS NULL AND r.nombre = 'Solo lectura';

INSERT INTO central.rol_permiso (rol_id, permiso_id, app_id)
SELECT r.rol_id, p.permiso_id, r.app_id
FROM central.rol r
JOIN central.permiso p ON p.codigo IN (
    'flota.cooperativas:leer', 'flota.agencias:leer', 'flota.vehiculos:leer', 'flota.asignaciones:leer',
    'flota.traslados:leer', 'reportes:leer',
    'flota.cooperativas:actualizar', 'flota.agencias:crear', 'flota.agencias:actualizar',
    'flota.vehiculos:actualizar', 'flota.asignaciones:crear', 'reportes:exportar')
WHERE r.org_id IS NULL AND r.nombre = 'Editor';

-- ── Roles de la Fase 1 (igual que la migración V011) ──────────────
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

-- ── Usuario administrador inicial ──────────────────────────────────
-- Contraseña inicial: la que se entregó fuera del repositorio (hash bcrypt, factor 12). Queda marcada debe_cambiar: la API debe obligar a cambiarla en el primer
-- ingreso (app.clave_cambiar).
INSERT INTO central.persona (tipo_documento, documento, nombres, email)
VALUES ('ruc', '1391936072001', 'Administrador SERLOGIN', 'admin@serlogin.com');

INSERT INTO central.usuario (persona_id, org_id)
SELECT p.persona_id, o.org_id FROM central.persona p, central.organizacion o
WHERE p.email = 'admin@serlogin.com' AND o.slug = 'serlogin';

INSERT INTO central.credencial (persona_id, hash_password, debe_cambiar)
SELECT persona_id, '$2a$12$WKJYp.0guvlZK7/yDmQJx.1hJT8J8rvAfaMBFE.vLUKRLIqhgETlK', TRUE
FROM central.persona WHERE email = 'admin@serlogin.com';

INSERT INTO central.usuario_rol (usuario_id, rol_id)
SELECT u.usuario_id, r.rol_id
FROM central.usuario u
JOIN central.persona p ON p.persona_id = u.persona_id
JOIN central.rol r ON r.org_id = u.org_id AND r.nombre = 'Administrador'
WHERE p.email = 'admin@serlogin.com';

COMMIT;

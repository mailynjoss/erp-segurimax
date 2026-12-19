-- Datos de negocio de DESARROLLO para serlogin_erp (inventados). Lo carga cargar_desarrollo.sh como superusuario,
-- después de replicar registry desde central. Placas, RUC y nombres son ficticios.
BEGIN;

-- ── Flota ──────────────────────────────────────────────────────────────
INSERT INTO flota.tipo_servicio (codigo, nombre, categoria_vehiculo) VALUES
    ('cambio_aceite', 'Cambio de aceite', 'moto'),
    ('mantenimiento_general', 'Mantenimiento general', NULL),
    ('frenos', 'Revisión de frenos', NULL);

INSERT INTO flota.regla_mantenimiento (org_id, tipo_servicio_id, intervalo_km, intervalo_dias)
SELECT o.org_id, ts.tipo_servicio_id, 3000, 90
FROM registry.organizacion o, flota.tipo_servicio ts
WHERE o.slug = 'serlogin' AND ts.codigo = 'cambio_aceite';

INSERT INTO flota.agencia (org_id, nombre, ciudad, provincia)
SELECT org_id, 'Matriz', 'Portoviejo', 'Manabí' FROM registry.organizacion WHERE slug = 'coop-demo-norte';

INSERT INTO flota.vehiculo (org_id, tipo_vehiculo_id, placa, numero_unidad, marca, modelo, anio, cilindraje, km_actuales)
SELECT o.org_id, tv.tipo_vehiculo_id, v.placa, v.unidad, 'Demo', v.modelo, 2024, 150, v.km
FROM (VALUES ('coop-demo-norte', 'DEM0001', 1, 'DM150', 1200),
             ('coop-demo-norte', 'DEM0002', 2, 'DM150', 4500),
             ('coop-demo-norte', 'DEM0003', 3, 'DM200', 800),
             ('coop-demo-sur',   'DEM0101', 1, 'DM150', 2300)) AS v(slug, placa, unidad, modelo, km)
JOIN registry.organizacion o ON o.slug = v.slug
JOIN flota.tipo_vehiculo tv ON tv.codigo = 'moto';

-- ── Inventario (lo maneja SERLOGIN) ────────────────────────────────────
INSERT INTO inventario.categoria (org_id, nombre, excluida_de_conteo)
SELECT o.org_id, c.nombre, c.excluida FROM registry.organizacion o,
    (VALUES ('Lubricantes', FALSE), ('Llantas', FALSE), ('Frenos', FALSE), ('Filtros', FALSE), ('Herramientas', TRUE)) AS c(nombre, excluida)
WHERE o.slug = 'serlogin';

INSERT INTO inventario.marca (org_id, nombre)
SELECT o.org_id, m FROM registry.organizacion o, unnest(ARRAY['Genérica', 'MarcaDemo']) AS m WHERE o.slug = 'serlogin';

INSERT INTO inventario.bodega (org_id, codigo, nombre, tipo)
SELECT org_id, 'BP', 'Bodega principal', 'principal' FROM registry.organizacion WHERE slug = 'serlogin';

INSERT INTO inventario.bodega (org_id, codigo, nombre, tipo, responsable_id)
SELECT u.org_id, 'MAL-TEC', 'Maleta del técnico de desarrollo', 'maleta', u.usuario_id
FROM registry.usuario u JOIN registry.organizacion o ON o.org_id = u.org_id AND o.slug = 'serlogin'
WHERE u.email = 'tecnico@desarrollo.test';

INSERT INTO inventario.producto (org_id, codigo, nombre, categoria_id, marca_id, unidad_medida, stock_min, precio_venta)
SELECT o.org_id, p.codigo, p.nombre, c.categoria_id, m.marca_id, p.unidad, p.minimo, p.precio
FROM registry.organizacion o
JOIN (VALUES ('ACE-20W50', 'Aceite 20W50 1 L',          'Lubricantes', 'litro',  10, 6.50),
             ('FIL-ACE-01','Filtro de aceite moto 150', 'Filtros',     'unidad',  5, 4.00),
             ('PAS-FRE-01','Pastillas de freno delanteras','Frenos',   'juego',   4, 9.80),
             ('LLA-90-90', 'Llanta 90/90-18',           'Llantas',     'unidad',  2, 38.00)) AS p(codigo, nombre, categoria, unidad, minimo, precio)
  ON TRUE
JOIN inventario.categoria c ON c.org_id = o.org_id AND c.nombre = p.categoria
JOIN inventario.marca m ON m.org_id = o.org_id AND m.nombre = 'Genérica'
WHERE o.slug = 'serlogin';

INSERT INTO inventario.proveedor (org_id, ruc, nombre, nombre_comercial)
SELECT org_id, '1390000099001', 'Repuestos Demo S.A.', 'Repuestos Demo' FROM registry.organizacion WHERE slug = 'serlogin';

-- Inventario inicial en la bodega principal: se crea en borrador y se confirma (la base escribe kárdex y stock).
WITH m AS (
    INSERT INTO inventario.movimiento (org_id, tipo, numero, bodega_destino_id, observacion)
    SELECT b.org_id, 'inventario_inicial', '', b.bodega_id, 'Carga inicial de desarrollo'
    FROM inventario.bodega b JOIN registry.organizacion o ON o.org_id = b.org_id AND o.slug = 'serlogin'
    WHERE b.codigo = 'BP'
    RETURNING movimiento_id, org_id
)
INSERT INTO inventario.movimiento_detalle (movimiento_id, producto_id, cantidad, costo_unitario)
SELECT m.movimiento_id, p.producto_id, v.cantidad, v.costo
FROM m JOIN (VALUES ('ACE-20W50', 40, 4.10), ('FIL-ACE-01', 20, 2.30), ('PAS-FRE-01', 12, 6.00), ('LLA-90-90', 6, 25.00))
            AS v(codigo, cantidad, costo) ON TRUE
JOIN inventario.producto p ON p.org_id = m.org_id AND p.codigo = v.codigo;


-- Repuestos a la maleta del técnico: queda "por confirmar" hasta que él la reciba (desde la app o la API).
WITH m AS (
    INSERT INTO inventario.movimiento (org_id, tipo, numero, bodega_origen_id, bodega_destino_id, observacion)
    SELECT bp.org_id, 'transferencia', '', bp.bodega_id, mal.bodega_id, 'Dotación inicial de la maleta'
    FROM inventario.bodega bp JOIN inventario.bodega mal ON mal.codigo = 'MAL-TEC' AND mal.org_id = bp.org_id
    JOIN registry.organizacion o ON o.org_id = bp.org_id AND o.slug = 'serlogin'
    WHERE bp.codigo = 'BP'
    RETURNING movimiento_id, org_id
)
INSERT INTO inventario.movimiento_detalle (movimiento_id, producto_id, cantidad)
SELECT m.movimiento_id, p.producto_id, v.cantidad
FROM m JOIN (VALUES ('ACE-20W50', 10), ('FIL-ACE-01', 5), ('PAS-FRE-01', 2)) AS v(codigo, cantidad) ON TRUE
JOIN inventario.producto p ON p.org_id = m.org_id AND p.codigo = v.codigo;


-- ── Taller de la Cooperativa Demo Norte: cada cooperativa tiene su inventario, sus técnicos y sus maletas ──
INSERT INTO flota.regla_mantenimiento (org_id, tipo_servicio_id, intervalo_km, intervalo_dias)
SELECT o.org_id, ts.tipo_servicio_id, 3000, 90
FROM registry.organizacion o, flota.tipo_servicio ts
WHERE o.slug = 'coop-demo-norte' AND ts.codigo = 'cambio_aceite';

INSERT INTO inventario.categoria (org_id, nombre)
SELECT o.org_id, c FROM registry.organizacion o, unnest(ARRAY['Lubricantes', 'Filtros', 'Frenos']) AS c
WHERE o.slug = 'coop-demo-norte';

INSERT INTO inventario.bodega (org_id, codigo, nombre, tipo)
SELECT org_id, 'BP', 'Bodega Norte', 'principal' FROM registry.organizacion WHERE slug = 'coop-demo-norte';

INSERT INTO inventario.bodega (org_id, codigo, nombre, tipo, responsable_id)
SELECT u.org_id, 'MAL-TEC', 'Maleta del técnico (Norte)', 'maleta', u.usuario_id
FROM registry.usuario u JOIN registry.organizacion o ON o.org_id = u.org_id AND o.slug = 'coop-demo-norte'
WHERE u.email = 'tecnico@desarrollo.test';

INSERT INTO inventario.producto (org_id, codigo, nombre, categoria_id, unidad_medida, stock_min)
SELECT o.org_id, p.codigo, p.nombre, c.categoria_id, p.unidad, p.minimo
FROM registry.organizacion o
JOIN (VALUES ('ACE-20W50', 'Aceite 20W50 1 L', 'Lubricantes', 'litro', 10),
             ('FIL-ACE-01','Filtro de aceite moto 150', 'Filtros', 'unidad', 5),
             ('PAS-FRE-01','Pastillas de freno delanteras', 'Frenos', 'juego', 4)) AS p(codigo, nombre, categoria, unidad, minimo) ON TRUE
JOIN inventario.categoria c ON c.org_id = o.org_id AND c.nombre = p.categoria
WHERE o.slug = 'coop-demo-norte';

WITH m AS (
    INSERT INTO inventario.movimiento (org_id, tipo, numero, bodega_destino_id, observacion)
    SELECT b.org_id, 'inventario_inicial', '', b.bodega_id, 'Carga inicial de desarrollo'
    FROM inventario.bodega b JOIN registry.organizacion o ON o.org_id = b.org_id AND o.slug = 'coop-demo-norte'
    WHERE b.codigo = 'BP'
    RETURNING movimiento_id, org_id
)
INSERT INTO inventario.movimiento_detalle (movimiento_id, producto_id, cantidad, costo_unitario)
SELECT m.movimiento_id, p.producto_id, v.cantidad, v.costo
FROM m JOIN (VALUES ('ACE-20W50', 30, 4.20), ('FIL-ACE-01', 12, 2.40), ('PAS-FRE-01', 6, 6.10)) AS v(codigo, cantidad, costo) ON TRUE
JOIN inventario.producto p ON p.org_id = m.org_id AND p.codigo = v.codigo;

WITH m AS (
    INSERT INTO inventario.movimiento (org_id, tipo, numero, bodega_origen_id, bodega_destino_id, observacion)
    SELECT bp.org_id, 'transferencia', '', bp.bodega_id, mal.bodega_id, 'Dotación inicial de la maleta'
    FROM inventario.bodega bp JOIN inventario.bodega mal ON mal.codigo = 'MAL-TEC' AND mal.org_id = bp.org_id
    JOIN registry.organizacion o ON o.org_id = bp.org_id AND o.slug = 'coop-demo-norte'
    WHERE bp.codigo = 'BP'
    RETURNING movimiento_id, org_id
)
INSERT INTO inventario.movimiento_detalle (movimiento_id, producto_id, cantidad)
SELECT m.movimiento_id, p.producto_id, v.cantidad
FROM m JOIN (VALUES ('ACE-20W50', 8), ('FIL-ACE-01', 4), ('PAS-FRE-01', 2)) AS v(codigo, cantidad) ON TRUE
JOIN inventario.producto p ON p.org_id = m.org_id AND p.codigo = v.codigo;

UPDATE inventario.movimiento SET estado = 'confirmado' WHERE estado = 'borrador';

COMMIT;

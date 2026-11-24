-- DATOS 100% SINTÉTICOS (inventados). Nunca pegar datos reales aquí.
-- Se carga como el superusuario de la base local, que se salta RLS; la API se conecta como
-- serlogin_app (rls.sql), que no.
--   org 1 y 2 = cooperativas demo · org 3 = SERLOGIN (plataforma)
INSERT INTO registry.organizacion (org_id, slug, nombre, tipo, estado) VALUES
 (1, 'coop-demo',   'Cooperativa Demo',   'cliente',  'activa'),
 (2, 'coop-demo-2', 'Cooperativa Demo 2', 'cliente',  'activa'),
 (3, 'serlogin',    'SERLOGIN Demo',      'serlogin', 'activa');

INSERT INTO registry.usuario (usuario_id, org_id, nombres, email, estado) VALUES
 (10, 3, 'Operador SERLOGIN Demo', 'operador@serlogin.demo', 'activo'),
 (11, 1, 'Jefe Cooperativa Demo',  'jefe@coop-demo.demo',    'activo');

-- Los catálogos (tipo_vehiculo, tipo_documento) los siembra el propio DDL.

INSERT INTO flota.agencia (org_id, nombre) VALUES
 (1, 'Agencia Norte'), (1, 'Agencia Centro'), (1, 'Agencia Sur'), (2, 'Agencia Única');

-- Cada vehículo nace con su período de propiedad (trigger propiedad_inicial).
INSERT INTO flota.vehiculo (org_id, tipo_vehiculo_id, placa, numero_unidad, color, marca, modelo, anio, cilindraje, km_actuales)
SELECT 1, (SELECT tipo_vehiculo_id FROM flota.tipo_vehiculo WHERE codigo = 'moto'), 'AAA' || lpad(g::text, 3, '0'), g,
       (ARRAY['AZUL','BLANCA','ROJA'])[1 + g % 3], 'MarcaX', 'Modelo125', 2022, 125, 1000 * g
FROM generate_series(1, 10) g;

INSERT INTO flota.vehiculo (org_id, tipo_vehiculo_id, placa, numero_unidad, color, marca, modelo, anio, cilindraje, km_actuales)
SELECT 2, (SELECT tipo_vehiculo_id FROM flota.tipo_vehiculo WHERE codigo = 'moto'), 'BBB' || lpad(g::text, 3, '0'), g,
       'NEGRA', 'MarcaY', 'Modelo150', 2023, 150, 500 * g
FROM generate_series(1, 2) g;

INSERT INTO flota.conductor (org_id, cedula, nombre, telefono, licencia_tipo, licencia_vencimiento)
SELECT 1, lpad((1000000000 + g)::text, 10, '0'), 'Conductor Demo ' || g, '0990000' || lpad(g::text, 3, '0'),
       'A', CURRENT_DATE + (g * 40)
FROM generate_series(1, 8) g;

-- 8 de las 10 motos con conductor; las otras 2 quedan sin asignar (una moto puede estar sin conductor).
INSERT INTO flota.asignacion_vehiculo (org_id, vehiculo_id, agencia_id, conductor_id, fecha_inicio)
SELECT 1, v.vehiculo_id, a.agencia_id, c.conductor_id, CURRENT_DATE - 90
FROM generate_series(1, 8) g
JOIN flota.vehiculo v ON v.org_id = 1 AND v.numero_unidad = g
JOIN flota.agencia a ON a.org_id = 1 AND a.nombre = (ARRAY['Agencia Norte','Agencia Centro','Agencia Sur'])[1 + g % 3]
JOIN flota.conductor c ON c.org_id = 1 AND c.cedula = lpad((1000000000 + g)::text, 10, '0');

-- DATOS 100% SINTÉTICOS (inventados). Nunca pegar datos reales aquí.
INSERT INTO registry.organizacion (org_id, slug, nombre, tipo, estado)
VALUES (1, 'coop-demo', 'Cooperativa Demo', 'cliente', 'activa');

INSERT INTO clientes.cliente_agencia (org_id, nombre) VALUES
 (1, 'Agencia Norte'), (1, 'Agencia Centro'), (1, 'Agencia Sur');

INSERT INTO flota.tipo_vehiculo (codigo, nombre, categoria) VALUES
 ('MOTO','Motocicleta','moto'), ('AUTO','Automóvil','auto'), ('CAMIONETA','Camioneta','camioneta');

INSERT INTO flota.tipo_documento (codigo, nombre, aplica_a) VALUES
 ('MATRICULA','Matrícula','vehiculo'), ('SOAT','SOAT','vehiculo'),
 ('CEDULA','Cédula','conductor'), ('LICENCIA','Licencia','conductor');

INSERT INTO flota.vehiculo (org_id, tipo_vehiculo_id, placa, numero_unidad, color, marca, modelo, anio, cilindraje, km_actuales)
SELECT 1, 1, 'AAA' || lpad(g::text, 3, '0'), g,
       (ARRAY['AZUL','BLANCA','ROJA'])[1 + g % 3], 'MarcaX', 'Modelo125', 2022, 125, 1000 * g
FROM generate_series(1, 10) g;

INSERT INTO flota.conductor (org_id, cedula, nombre, telefono, licencia_tipo, licencia_vencimiento)
SELECT 1, lpad((1000000000 + g)::text, 10, '0'), 'Conductor Demo ' || g, '0990000' || lpad(g::text, 3, '0'),
       'A', CURRENT_DATE + (g * 40)
FROM generate_series(1, 8) g;

INSERT INTO flota.asignacion_vehiculo (org_id, vehiculo_id, cliente_agencia_id, conductor_id, fecha_inicio)
SELECT 1, g, 1 + g % 3, g, CURRENT_DATE - 90
FROM generate_series(1, 8) g;

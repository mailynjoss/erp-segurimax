-- Datos de DESARROLLO para serlogin_central (inventados). Se carga después de las migraciones y del seed 001.
-- NUNCA en producción: deja usuarios con una contraseña conocida.
--   Contraseña de todos: Desarrollo-2026
BEGIN;

INSERT INTO central.organizacion (slug, nombre, ruc, tipo) VALUES
    ('coop-demo-norte', 'Cooperativa Demo Norte', '1390000001001', 'cliente'),
    ('coop-demo-sur',   'Cooperativa Demo Sur',   '1390000002001', 'cliente');

INSERT INTO central.persona (tipo_documento, documento, nombres, email) VALUES
    ('cedula', '0900000001', 'Admin Desarrollo',     'admin@desarrollo.test'),
    ('cedula', '0900000002', 'Monitoreo Desarrollo', 'monitoreo@desarrollo.test'),
    ('cedula', '0900000003', 'Técnico Desarrollo',   'tecnico@desarrollo.test'),
    ('cedula', '0900000004', 'Vendedor Desarrollo',  'vendedor@desarrollo.test'),
    ('cedula', '0900000005', 'Consulta Coop Norte',  'consulta@desarrollo.test');

INSERT INTO central.credencial (persona_id, hash_password, debe_cambiar)
SELECT persona_id, crypt('Desarrollo-2026', gen_salt('bf', 10)), FALSE
FROM central.persona WHERE email LIKE '%@desarrollo.test';

-- Cuentas: los cuatro primeros en SERLOGIN; "consulta" en la Cooperativa Demo Norte. El técnico y el vendedor
-- tienen además cuenta en la Cooperativa Demo Norte, que tiene su propio taller e inventario.
INSERT INTO central.usuario (persona_id, org_id)
SELECT p.persona_id, o.org_id FROM central.persona p
JOIN central.organizacion o ON o.slug = CASE WHEN p.email = 'consulta@desarrollo.test' THEN 'coop-demo-norte' ELSE 'serlogin' END
WHERE p.email LIKE '%@desarrollo.test';

INSERT INTO central.usuario (persona_id, org_id)
SELECT p.persona_id, o.org_id FROM central.persona p JOIN central.organizacion o ON o.slug = 'coop-demo-norte'
WHERE p.email IN ('tecnico@desarrollo.test', 'vendedor@desarrollo.test');

INSERT INTO central.usuario_rol (usuario_id, rol_id)
SELECT u.usuario_id, r.rol_id
FROM central.usuario u JOIN central.persona p ON p.persona_id = u.persona_id
JOIN central.rol r ON r.nombre = CASE p.email
        WHEN 'admin@desarrollo.test'     THEN 'Administrador'
        WHEN 'monitoreo@desarrollo.test' THEN 'Oficial de monitoreo'
        WHEN 'tecnico@desarrollo.test'   THEN 'Técnico'
        WHEN 'vendedor@desarrollo.test'  THEN 'Vendedor'
        WHEN 'consulta@desarrollo.test'  THEN 'Solo lectura' END
   AND (r.org_id = u.org_id OR r.org_id IS NULL)
WHERE p.email LIKE '%@desarrollo.test';

-- Cliente OAuth de desarrollo: público (web y app con PKCE, sin secreto). Solo HTTPS, como exige la base.
UPDATE oauth.credencial_cliente
SET confidencial = FALSE, client_secret_hash = NULL,
    redirect_uris = ARRAY['https://localhost:3000/auth/callback', 'https://app.desarrollo.test/auth/callback']
WHERE client_id = 'serlogin-erp-desarrollo';

COMMIT;

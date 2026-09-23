-- Pruebas de la base CENTRAL (serlogin_central): identidad, roles, login y RLS.
-- Corre dentro de una transacción que se deshace al final.
--   npm run db:probar   (corre esta y la del negocio)

\set ON_ERROR_STOP on
\set QUIET on
\pset tuples_only on
\o /dev/null
BEGIN;

CREATE SCHEMA prueba;
GRANT USAGE ON SCHEMA prueba TO serlogin_app;
CREATE FUNCTION prueba.anotar(caso text, ok boolean, detalle text) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('prueba.lineas',
    coalesce(current_setting('prueba.lineas', true), '')
      || CASE WHEN ok THEN 'ok' ELSE 'FALLA' END || E'\t' || caso || E'\t' || coalesce(detalle, '') || E'\n', false)
$$;
CREATE FUNCTION prueba.probar(caso text, esperado text, sentencia text, patron text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE obtenido text := 'acepta'; error text;
BEGIN
  BEGIN EXECUTE sentencia; EXCEPTION WHEN others THEN obtenido := 'rechaza'; error := SQLERRM; END;
  PERFORM prueba.anotar(caso,
    obtenido = esperado AND (patron IS NULL OR obtenido = 'acepta' OR error ILIKE '%' || patron || '%'),
    CASE WHEN obtenido <> esperado THEN 'esperaba ' || esperado || coalesce(': ' || error, '')
         WHEN patron IS NOT NULL AND obtenido = 'rechaza' AND error NOT ILIKE '%' || patron || '%' THEN 'rechazó por otra razón: ' || error END);
END $$;
CREATE FUNCTION prueba.comprobar(caso text, consulta text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE resultado boolean; error text;
BEGIN
  BEGIN EXECUTE consulta INTO resultado; EXCEPTION WHEN others THEN resultado := false; error := SQLERRM; END;
  PERFORM prueba.anotar(caso, coalesce(resultado, false), CASE WHEN NOT coalesce(resultado, false) THEN coalesce(error, 'la condición no se cumple') END);
END $$;

-- ── datos ──
SELECT set_config('app.org_id','3',true), set_config('app.usuario_id','1',true);
INSERT INTO central.organizacion(org_id,slug,nombre,ruc,tipo) VALUES
  (1,'a','Cooperativa A','111','cliente'), (2,'b','Cooperativa B','222','cliente'), (3,'serlogin','SERLOGIN','1391936072001','serlogin');
INSERT INTO central.usuario(usuario_id,org_id,email,tipo_documento,documento,nombres,estado) VALUES
  (1,3,'admin@serlogin.ec','cedula','1300000001','Admin','activo'),
  (10,1,'jefe@a.ec','cedula','1300000010','Jefe','activo'),
  (13,1,'bloq@a.ec','cedula','1300000013','Bloqueado','bloqueado'),
  (20,2,'jefe@b.ec','cedula','1300000020','Jefe B','activo');
INSERT INTO central.credencial(usuario_id,hash_password) VALUES (10,'$2b$10$hash'),(13,'$2b$10$hash'),(20,'$2b$10$hash');
INSERT INTO central.modulo(modulo_id,codigo,nombre) VALUES (1,'inventario','Inventario');

-- ── estructura ──
SELECT prueba.probar('RUC repetido en organizaciones activas', 'rechaza',
  $q$INSERT INTO central.organizacion(slug,nombre,ruc,tipo) VALUES ('c','Otra','111','cliente')$q$, 'uq_organizacion_ruc');
SELECT prueba.probar('mismo email en dos organizaciones distintas', 'acepta',
  $q$INSERT INTO central.usuario(org_id,email,tipo_documento,documento,nombres) VALUES (2,'jefe@a.ec','cedula','1300000099','Homónimo')$q$);
SELECT prueba.probar('mismo email dos veces en la misma organización', 'rechaza',
  $q$INSERT INTO central.usuario(org_id,email,tipo_documento,documento,nombres) VALUES (1,'jefe@a.ec','cedula','1300000098','Dup')$q$, 'uq_usuario_email');
SELECT prueba.probar('primer rol global "admin"', 'acepta', $q$INSERT INTO central.rol(nombre) VALUES ('admin')$q$);
SELECT prueba.probar('segundo rol global "admin"', 'rechaza', $q$INSERT INTO central.rol(nombre) VALUES ('admin')$q$, 'uq_rol_nombre');
SELECT prueba.comprobar('la auditoría registró la creación de usuarios',
  $q$SELECT count(*) >= 4 FROM central.audit_log WHERE entidad='central.usuario' AND accion='insert'$q$);
SELECT prueba.comprobar('la auditoría no guarda el hash de la contraseña',
  $q$SELECT count(*) = 0 FROM central.audit_log WHERE datos_despues ? 'hash_password'$q$);
SELECT prueba.comprobar('la réplica expone lo que el negocio necesita',
  $q$SELECT nombre='Cooperativa A' AND tipo='cliente' FROM app.replica_organizacion(1)$q$);

-- ── RLS ──
SELECT prueba.comprobar('RLS: todas las tablas la tienen activada y forzada',
  $q$SELECT count(*) = 0 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE c.relkind = 'r' AND n.nspname IN ('central','oauth') AND NOT (c.relrowsecurity AND c.relforcerowsecurity)$q$);
SELECT prueba.comprobar('RLS: ninguna tabla quedó sin política',
  $q$SELECT count(*) = 0 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE c.relkind = 'r' AND n.nspname IN ('central','oauth')
       AND NOT EXISTS (SELECT 1 FROM pg_policies p WHERE p.schemaname = n.nspname AND p.tablename = c.relname)$q$);

SET LOCAL ROLE serlogin_app;
SELECT set_config('app.org_id', '', true), set_config('app.usuario_id', '', true);
SELECT prueba.comprobar('RLS: sin organización no se ve ningún usuario', $q$SELECT count(*) = 0 FROM central.usuario$q$);
SELECT prueba.comprobar('RLS: los módulos se leen sin organización', $q$SELECT count(*) > 0 FROM central.modulo$q$);
SELECT prueba.comprobar('login: encuentra al usuario activo', $q$SELECT count(*) = 1 FROM app.login_buscar('jefe@a.ec')$q$);
SELECT prueba.comprobar('login: NO devuelve al bloqueado', $q$SELECT count(*) = 0 FROM app.login_buscar('bloq@a.ec')$q$);
SELECT prueba.comprobar('login: devuelve la organización para el token', $q$SELECT org_id = 1 FROM app.login_buscar('jefe@a.ec') LIMIT 1$q$);

SELECT set_config('app.org_id', '1', true), set_config('app.usuario_id', '10', true);
SELECT prueba.comprobar('RLS: A ve solo sus usuarios', $q$SELECT count(*) > 0 AND bool_and(org_id = 1) FROM central.usuario$q$);
SELECT prueba.comprobar('RLS: A no ve las credenciales de B', $q$SELECT count(*) = 0 FROM central.credencial WHERE usuario_id = 20$q$);
SELECT prueba.probar('RLS: A no puede crear un usuario en B', 'rechaza',
  $q$INSERT INTO central.usuario(org_id,email,tipo_documento,documento,nombres) VALUES (2,'x@b.ec','cedula','1300000097','X')$q$, 'row-level security');
SELECT prueba.comprobar('RLS: A no puede convertirse en plataforma',
  $q$WITH u AS (UPDATE central.organizacion SET tipo = 'serlogin' WHERE org_id = 1 RETURNING 1) SELECT (SELECT count(*) FROM u) = 0$q$);
SELECT prueba.comprobar('RLS: A ve los roles globales', $q$SELECT count(*) > 0 FROM central.rol WHERE org_id IS NULL$q$);
SELECT prueba.probar('RLS: A no puede crear un rol global', 'rechaza', $q$INSERT INTO central.rol(nombre) VALUES ('superadmin')$q$, 'row-level security');
SELECT prueba.probar('RLS: la app no puede borrar la auditoría', 'rechaza', $q$DELETE FROM central.audit_log$q$, 'permission denied');
SELECT prueba.probar('RLS: A no administra aplicaciones OAuth', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(client_id,client_secret_hash,nombre) VALUES ('app-a','h','App A')$q$, 'row-level security');

SELECT set_config('app.org_id', '3', true);
SELECT prueba.comprobar('RLS: SERLOGIN ve los usuarios de todas las organizaciones', $q$SELECT count(DISTINCT org_id) = 3 FROM central.usuario$q$);
SELECT prueba.probar('RLS: SERLOGIN sí administra aplicaciones OAuth', 'acepta',
  $q$INSERT INTO oauth.credencial_cliente(client_id,client_secret_hash,nombre) VALUES ('app-movil','h','App móvil')$q$);
RESET ROLE;

-- ── resultado ──
\o
SELECT CASE split_part(l, E'\t', 1) WHEN 'ok' THEN '  ok     ' ELSE '  FALLA  ' END || split_part(l, E'\t', 2)
       || CASE WHEN split_part(l, E'\t', 3) <> '' THEN '  (' || split_part(l, E'\t', 3) || ')' ELSE '' END
FROM unnest(string_to_array(rtrim(current_setting('prueba.lineas'), E'\n'), E'\n')) AS l;
SELECT count(*) FILTER (WHERE l LIKE 'ok' || E'\t' || '%') || ' de ' || count(*) || ' casos correctos (base central)'
FROM unnest(string_to_array(rtrim(current_setting('prueba.lineas'), E'\n'), E'\n')) AS l;
DO $$ BEGIN
  IF current_setting('prueba.lineas') LIKE '%FALLA' || E'\t' || '%' THEN RAISE EXCEPTION 'hay casos de integridad que fallan'; END IF;
END $$;
ROLLBACK;

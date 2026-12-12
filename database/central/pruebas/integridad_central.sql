-- Pruebas de la base CENTRAL (serlogin_central): identidad, roles, login y RLS.
-- Corre dentro de una transacción que se deshace al final.
--   npm run db:probar   (corre esta y la del negocio)

\set ON_ERROR_STOP on
\set QUIET on
\pset tuples_only on
\o /dev/null
BEGIN;

CREATE SCHEMA prueba;
GRANT USAGE ON SCHEMA prueba TO central_api;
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
INSERT INTO central.persona(persona_id,tipo_documento,documento,nombres,email) VALUES
  (1,'cedula','1300000001','Admin','admin@serlogin.ec'),
  (10,'cedula','1300000010','Jefe','jefe@a.ec'),
  (13,'cedula','1300000013','Bloqueado','bloq@a.ec'),
  (20,'cedula','1300000020','Jefe B','jefe@b.ec'),
  (30,'cedula','1300000030','Multi','multi@x.ec');
-- usuario = persona + organización; la persona 30 tiene cuenta en las organizaciones 1 y 2
INSERT INTO central.usuario(usuario_id,persona_id,org_id,estado) VALUES
  (1,1,3,'activo'), (10,10,1,'activo'), (13,13,1,'bloqueado'), (20,20,2,'activo'), (31,30,1,'activo'), (32,30,2,'activo');
INSERT INTO central.credencial(persona_id,hash_password) VALUES (10,'$2b$10$hash'),(13,'$2b$10$hash'),(20,'$2b$10$hash'),(30,'$2b$10$hash');
-- dos aplicaciones: una web (con módulos y credencial de producción) y un servicio sistema a sistema
INSERT INTO central.aplicacion(app_id,codigo,nombre,tipo,criticidad,estado,area_responsable,contacto_tecnico) VALUES
  (1,'app-test','App de prueba','web','alta','produccion','TICS','ti@serlogin.ec'),
  (2,'servicio-test','Servicio de prueba','api_servicio','baja','desarrollo','TICS','ti@serlogin.ec');
INSERT INTO oauth.credencial_cliente(cliente_id,app_id,entorno,client_id,client_secret_hash,nombre,redirect_uris) VALUES (1,1,'produccion','app-test','h','App de prueba', ARRAY['https://app.test/cb']);
INSERT INTO central.modulo(modulo_id,app_id,codigo,nombre) VALUES (1,1,'inventario','Inventario');
-- los ids de arriba son fijos: se adelanta el contador para que los INSERT sin id no choquen con ellos
SELECT setval(pg_get_serial_sequence('central.organizacion','org_id'), 100),
       setval(pg_get_serial_sequence('central.persona','persona_id'), 100),
       setval(pg_get_serial_sequence('central.usuario','usuario_id'), 100),
       setval(pg_get_serial_sequence('central.aplicacion','app_id'), 100);

-- permisos, roles y tokens de prueba (ids fijos; las pruebas de abajo los usan)
INSERT INTO central.modulo(modulo_id,app_id,codigo,nombre) VALUES (2,1,'flota','Flota');
INSERT INTO central.accion(accion_id,modulo_id,codigo,nombre) VALUES (1,1,'leer','Consultar'),(2,2,'leer','Consultar'),(3,2,'crear','Crear');
INSERT INTO central.permiso(permiso_id,modulo_id,accion_id,codigo,descripcion) VALUES (1,1,1,'inventario:leer','Consultar inventario');
INSERT INTO central.rol(rol_id,org_id,app_id,nombre) VALUES (50,1,1,'Jefe A'),(51,2,1,'Jefe B'),(52,1,1,'Auxiliar A');
INSERT INTO central.usuario_evento(usuario_id,tipo) VALUES (10,'login');
INSERT INTO central.permiso(permiso_id,modulo_id,accion_id,codigo,descripcion) VALUES (2,2,2,'flota:leer','Consultar flota');
INSERT INTO central.rol_permiso(rol_id,permiso_id,app_id) VALUES (50,1,1),(51,1,1);
INSERT INTO central.usuario_rol(usuario_id,rol_id) VALUES (10,50),(13,50),(20,51);
INSERT INTO oauth.refresh_token(cliente_id,usuario_id,valor_hash,expira_en,revocado,revocado_en) VALUES
  (1,10,'vigente', now() + interval '1 day', false, NULL),
  (1,10,'vencido', now() - interval '1 day', false, NULL),
  (1,10,'revocado', now() + interval '1 day', true, now()),
  (1,10,'r-rotar', now() + interval '1 day', false, NULL),
  (1,10,'r-vencido-rot', now() - interval '1 hour', false, NULL),
  (1,13,'r-bloqueado', now() + interval '1 day', false, NULL);

SELECT setval(pg_get_serial_sequence('central.permiso','permiso_id'), 100),
       setval(pg_get_serial_sequence('central.modulo','modulo_id'), 100),
       setval(pg_get_serial_sequence('central.accion','accion_id'), 100),
       setval(pg_get_serial_sequence('oauth.credencial_cliente','cliente_id'), 100);

-- ── estructura ──
SELECT prueba.probar('permiso con una acción de OTRO módulo', 'rechaza',
  $q$INSERT INTO central.permiso(modulo_id,accion_id,codigo,descripcion) VALUES (1,3,'flota:crear','prueba')$q$, 'fk_permiso_accion');
SELECT prueba.probar('permiso con una acción de su propio módulo', 'acepta',
  $q$INSERT INTO central.permiso(modulo_id,accion_id,codigo,descripcion) VALUES (2,3,'flota:crear','prueba')$q$);
SELECT prueba.probar('permiso con un nombre que no es módulo:acción', 'rechaza',
  $q$INSERT INTO central.permiso(modulo_id,accion_id,codigo,descripcion) VALUES (1,1,'inventario:ver','prueba')$q$, 'debe llamarse');
SELECT prueba.probar('el código de un permiso (contrato con las apps) no se cambia', 'rechaza',
  $q$UPDATE central.permiso SET codigo = 'inventario:consultar' WHERE permiso_id = 1$q$, 'contrato');
SELECT prueba.probar('un módulo debe pertenecer a una aplicación registrada', 'rechaza',
  $q$INSERT INTO central.modulo(app_id,codigo,nombre) VALUES (999,'huerfano','Sin dueño')$q$, 'fk_modulo_aplicacion');
SELECT prueba.probar('RUC repetido en organizaciones activas', 'rechaza',
  $q$INSERT INTO central.organizacion(slug,nombre,ruc,tipo) VALUES ('c','Otra','111','cliente')$q$, 'uq_organizacion_ruc');
SELECT prueba.probar('una persona con cuenta en dos organizaciones', 'acepta',
  $q$INSERT INTO central.persona(tipo_documento,documento,nombres,email) VALUES ('cedula','1300000040','Doble','doble@x.ec');
     INSERT INTO central.usuario(persona_id,org_id) SELECT persona_id, o FROM central.persona, unnest(ARRAY[1,2]) AS o WHERE email = 'doble@x.ec'$q$);
SELECT prueba.probar('la misma persona dos veces en la misma organización', 'rechaza',
  $q$INSERT INTO central.usuario(persona_id,org_id) VALUES (30,1)$q$, 'uq_usuario_persona_org');
SELECT prueba.probar('otra persona con el mismo correo', 'rechaza',
  $q$INSERT INTO central.persona(tipo_documento,documento,nombres,email) VALUES ('cedula','1300000099','Homónimo','jefe@a.ec')$q$, 'uq_persona_email');
SELECT prueba.probar('otra persona con el mismo documento', 'rechaza',
  $q$INSERT INTO central.persona(tipo_documento,documento,nombres,email) VALUES ('cedula','1300000010','Otra','otra@a.ec')$q$, 'uq_persona_documento');
SELECT prueba.probar('baja lógica: no se borra una persona que tiene cuentas', 'rechaza', $q$DELETE FROM central.persona WHERE persona_id = 10$q$, 'foreign key');
SELECT prueba.comprobar('dar de alta: una persona nueva se crea y devuelve su id',
  $q$SELECT central.persona_asegurar('cedula','1300000050','Nueva','nueva@x.ec') IS NOT NULL$q$);
SELECT prueba.comprobar('dar de alta: la misma persona (mismo documento y correo) se reutiliza',
  $q$SELECT central.persona_asegurar('cedula','1300000050','Nueva','nueva@x.ec') = (SELECT persona_id FROM central.persona WHERE documento = '1300000050') AND (SELECT count(*) FROM central.persona WHERE documento = '1300000050') = 1$q$);
SELECT prueba.comprobar('dar de alta: un documento ya registrado con otro correo no se enlaza (devuelve NULL)',
  $q$SELECT central.persona_asegurar('cedula','1300000050','Nueva','otro@x.ec') IS NULL$q$);
SELECT prueba.probar('primer rol global "admin"', 'acepta', $q$INSERT INTO central.rol(app_id,nombre) VALUES (1,'admin')$q$);
SELECT prueba.probar('segundo rol global "admin"', 'rechaza', $q$INSERT INTO central.rol(app_id,nombre) VALUES (1,'admin')$q$, 'uq_rol_nombre');
SELECT prueba.comprobar('la auditoría registró la creación de usuarios',
  $q$SELECT count(*) >= 4 FROM central.audit_log WHERE entidad='central.usuario' AND accion='insert'$q$);
SELECT prueba.comprobar('la auditoría no guarda el hash de la contraseña',
  $q$SELECT count(*) = 0 FROM central.audit_log WHERE datos_despues ? 'hash_password'$q$);
SELECT prueba.comprobar('la réplica expone lo que el negocio necesita',
  $q$SELECT nombre='Cooperativa A' AND tipo='cliente' FROM app.replica_organizacion(1)$q$);

-- ── reglas de OAuth y de tokens (se ejecutan como superusuario; los resultados no dependen del rol) ──
SELECT prueba.probar('un permiso sin descripción', 'rechaza',
  $q$INSERT INTO central.permiso(modulo_id,accion_id,codigo) VALUES (2,2,'flota:leer')$q$, 'descripcion');
SELECT prueba.probar('un permiso con descripción en blanco', 'rechaza',
  $q$INSERT INTO central.permiso(modulo_id,accion_id,codigo,descripcion) VALUES (2,2,'flota:leer','  ')$q$, 'ck_permiso_descripcion');
SELECT prueba.probar('cuenta de servicio con client_credentials', 'acepta',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,tipo,grant_types) VALUES (2,'produccion','svc-1','h','Servicio','servicio','{client_credentials}')$q$);
SELECT prueba.probar('cuenta de servicio con refresh token o redirect', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,tipo,grant_types) VALUES (2,'desarrollo','svc-2','h','Servicio','servicio','{client_credentials,refresh_token}')$q$, 'ck_cliente_servicio');
SELECT prueba.probar('cuenta de servicio con redirect_uri', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,tipo,grant_types,redirect_uris) VALUES (2,'desarrollo','svc-3','h','Servicio','servicio','{client_credentials}',ARRAY['https://x.test/cb'])$q$, 'ck_cliente_servicio');
SELECT prueba.probar('aplicación de personas con client_credentials', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,grant_types) VALUES (1,'desarrollo','app-x','h','App','{authorization_code,client_credentials}')$q$, 'ck_cliente_servicio');
SELECT prueba.probar('migración: cuenta pendiente de decidir', 'acepta',
  $q$INSERT INTO central.mapeo_usuario_legado(sistema,legado_id,documento) VALUES ('erp_anterior','17','1300000010')$q$);
SELECT prueba.probar('migración: marcar como migrada sin persona', 'rechaza',
  $q$INSERT INTO central.mapeo_usuario_legado(sistema,legado_id,estado) VALUES ('erp_anterior','18','migrado')$q$, 'ck_mapeo_persona');
SELECT prueba.probar('migración: cuenta duplicada apunta a la persona que se conservó', 'acepta',
  $q$INSERT INTO central.mapeo_usuario_legado(sistema,legado_id,estado,persona_id) VALUES ('gps_anterior','9','duplicado',10)$q$);
SELECT prueba.probar('migración: la misma cuenta legada dos veces', 'rechaza',
  $q$INSERT INTO central.mapeo_usuario_legado(sistema,legado_id) VALUES ('erp_anterior','17')$q$, 'uq_mapeo_legado');
SELECT prueba.probar('redirect_uri con http (no HTTPS)', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,redirect_uris) VALUES (2,'desarrollo','x1','h','X',ARRAY['http://app.test/cb'])$q$, 'ck_cliente_redirect_https');
SELECT prueba.probar('redirect_uri con comodín', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,redirect_uris) VALUES (2,'desarrollo','x2','h','X',ARRAY['https://*.test/cb'])$q$, 'ck_cliente_redirect_https');
SELECT prueba.probar('redirect_uri con fragmento', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,redirect_uris) VALUES (2,'desarrollo','x3','h','X',ARRAY['https://app.test/cb#a'])$q$, 'ck_cliente_redirect_https');
SELECT prueba.probar('aplicación con redirect_uri HTTPS exacta', 'acepta',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,redirect_uris) VALUES (2,'pruebas','x4','h','X',ARRAY['https://app.test/cb','https://app.test/otra'])$q$);

-- catálogo de aplicaciones y entornos
SELECT prueba.probar('aplicación con un tipo que no está en el catálogo', 'rechaza',
  $q$INSERT INTO central.aplicacion(codigo,nombre,tipo,area_responsable,contacto_tecnico) VALUES ('t1','T','holograma','TICS','ti@x.ec')$q$, 'tipo_fkey');
SELECT prueba.probar('aplicación con criticidad fuera del catálogo', 'rechaza',
  $q$INSERT INTO central.aplicacion(codigo,nombre,tipo,criticidad,area_responsable,contacto_tecnico) VALUES ('t2','T','web','urgente','TICS','ti@x.ec')$q$, 'criticidad_fkey');
SELECT prueba.probar('aplicación con estado fuera del catálogo', 'rechaza',
  $q$INSERT INTO central.aplicacion(codigo,nombre,tipo,estado,area_responsable,contacto_tecnico) VALUES ('t3','T','web','fantasma','TICS','ti@x.ec')$q$, 'estado_fkey');
SELECT prueba.probar('aplicación sin área responsable', 'rechaza',
  $q$INSERT INTO central.aplicacion(codigo,nombre,tipo,area_responsable,contacto_tecnico) VALUES ('t4','T','web','  ','ti@x.ec')$q$, 'ck_aplicacion_area');
SELECT prueba.probar('aplicación con un contacto técnico que no es un correo', 'rechaza',
  $q$INSERT INTO central.aplicacion(codigo,nombre,tipo,area_responsable,contacto_tecnico) VALUES ('t5','T','web','TICS','sin-arroba')$q$, 'ck_aplicacion_contacto');
SELECT prueba.probar('código de aplicación con mayúsculas', 'rechaza',
  $q$INSERT INTO central.aplicacion(codigo,nombre,tipo,area_responsable,contacto_tecnico) VALUES ('Mi App','T','web','TICS','ti@x.ec')$q$, 'ck_aplicacion_codigo');
SELECT prueba.probar('código de aplicación repetido', 'rechaza',
  $q$INSERT INTO central.aplicacion(codigo,nombre,tipo,area_responsable,contacto_tecnico) VALUES ('app-test','T','web','TICS','ti@x.ec')$q$, 'uq_aplicacion_codigo');
SELECT prueba.probar('aplicación con solo lo obligatorio', 'acepta',
  $q$INSERT INTO central.aplicacion(codigo,nombre,tipo,area_responsable,contacto_tecnico) VALUES ('minima','Mínima','lotes','TICS','ti@x.ec')$q$);
SELECT prueba.comprobar('una aplicación nueva nace con criticidad media y en desarrollo',
  $q$SELECT criticidad = 'media' AND estado = 'desarrollo' FROM central.aplicacion WHERE codigo = 'minima'$q$);
SELECT prueba.probar('dos credenciales del mismo entorno para una aplicación', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre) VALUES (1,'produccion','otra-prod','h','Otra')$q$, 'uq_credencial_cliente_entorno');
SELECT prueba.probar('credencial con un entorno que no existe', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre) VALUES (1,'staging','stg','h','Stg')$q$, 'entorno_fkey');
SELECT prueba.probar('credencial sin aplicación', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre) VALUES (999,'pruebas','huerfana','h','X')$q$, 'app_id_fkey');
SELECT prueba.probar('otro entorno de la misma aplicación con su propio client_id y redirect_uri', 'acepta',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,redirect_uris) VALUES (1,'pruebas','app-test-pruebas','h','Pruebas',ARRAY['https://pruebas.app.test/cb'])$q$);
SELECT prueba.probar('la misma redirect_uri en dos entornos de una aplicación', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,redirect_uris) VALUES (1,'desarrollo','app-test-dev','h','Dev',ARRAY['https://app.test/cb'])$q$, 'no puede repetirse');
SELECT prueba.probar('cambiar la redirect_uri de un entorno a una usada por otro', 'rechaza',
  $q$UPDATE oauth.credencial_cliente SET redirect_uris = ARRAY['https://app.test/cb'] WHERE client_id = 'app-test-pruebas'$q$, 'no puede repetirse');
SELECT prueba.probar('baja lógica: no se borra una aplicación que tiene módulos y credenciales', 'rechaza', $q$DELETE FROM central.aplicacion WHERE app_id = 1$q$, 'foreign key');
SELECT prueba.probar('aplicación con un refresh token activo y su credencial', 'acepta',
  $q$INSERT INTO central.aplicacion(app_id,codigo,nombre,tipo,area_responsable,contacto_tecnico) VALUES (4,'app-baja','Se retira','movil','TICS','ti@x.ec');
     INSERT INTO oauth.credencial_cliente(cliente_id,app_id,entorno,client_id,client_secret_hash,nombre) VALUES (4,4,'produccion','app-baja-prod','h','Baja');
     INSERT INTO oauth.refresh_token(cliente_id,usuario_id,valor_hash,expira_en) VALUES (4,10,'baja-1', now() + interval '1 day')$q$);
SELECT prueba.probar('dar de baja la aplicación', 'acepta', $q$UPDATE central.aplicacion SET estado = 'baja' WHERE app_id = 4$q$);
SELECT prueba.comprobar('la baja de la aplicación revoca sus credenciales',
  $q$SELECT estado = 'revocado' FROM oauth.credencial_cliente WHERE cliente_id = 4$q$);
SELECT prueba.comprobar('la baja de la aplicación revoca sus refresh tokens',
  $q$SELECT revocado AND revocado_en IS NOT NULL FROM oauth.refresh_token WHERE valor_hash = 'baja-1'$q$);
SELECT prueba.probar('una aplicación dada de baja no se reactiva', 'rechaza',
  $q$UPDATE central.aplicacion SET estado = 'produccion' WHERE app_id = 4$q$, 'no se reactiva');
SELECT prueba.probar('una aplicación dada de baja no recibe credenciales activas', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre) VALUES (4,'pruebas','app-baja-pruebas','h','X')$q$, 'dada de baja');
SELECT prueba.probar('ni reactivar la credencial de una aplicación dada de baja', 'rechaza',
  $q$UPDATE oauth.credencial_cliente SET estado = 'activo' WHERE cliente_id = 4$q$, 'dada de baja');
SELECT prueba.probar('token de acceso de 20 minutos (demasiado largo)', 'rechaza',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('token_acceso_minutos','20','int')$q$, 'ck_parametro_limites');
SELECT prueba.probar('token de acceso de 3 minutos (demasiado corto)', 'rechaza',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('token_acceso_minutos','3','int')$q$, 'ck_parametro_limites');
SELECT prueba.probar('token de acceso que no es un número', 'rechaza',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('token_acceso_minutos','diez','string')$q$, 'ck_parametro_limites');
SELECT prueba.probar('token de acceso de 10 minutos', 'acepta',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('token_acceso_minutos','10','int')$q$);
SELECT prueba.probar('refresh token de 365 días (más de 90)', 'rechaza',
  $q$INSERT INTO central.parametro_config(org_id,clave,valor,tipo_valor) VALUES (1,'refresh_dias','365','int')$q$, 'ck_parametro_limites');
SELECT prueba.probar('refresh token de 0 días', 'rechaza',
  $q$INSERT INTO central.parametro_config(org_id,clave,valor,tipo_valor) VALUES (1,'refresh_dias','0','int')$q$, 'ck_parametro_limites');
SELECT prueba.probar('caché de permisos de un día', 'rechaza',
  $q$INSERT INTO central.parametro_config(org_id,clave,valor,tipo_valor) VALUES (1,'cache_permisos_segundos','86400','int')$q$, 'ck_parametro_limites');
SELECT prueba.probar('refresh de 30 días y caché de 60 segundos', 'acepta',
  $q$INSERT INTO central.parametro_config(org_id,clave,valor,tipo_valor) VALUES (1,'refresh_dias','30','int'),(1,'cache_permisos_segundos','60','int')$q$);
SELECT prueba.probar('refresh revocado sin fecha de revocación', 'rechaza',
  $q$INSERT INTO oauth.refresh_token(cliente_id,usuario_id,valor_hash,expira_en,revocado) VALUES (1,10,'sin-fecha', now() + interval '1 day', true)$q$, 'ck_refresh_revocado');
SELECT prueba.probar('dispositivo activo pero con fecha de revocación', 'rechaza',
  $q$INSERT INTO central.dispositivo(usuario_id,plataforma,push_token,activo,revocado_en) VALUES (10,'web','tok-inconsistente',true,now())$q$, 'ck_dispositivo_revocado');
SELECT prueba.probar('baja lógica: no se borra un usuario con roles asignados', 'rechaza', $q$DELETE FROM central.usuario WHERE usuario_id = 10$q$, 'foreign key');
SELECT prueba.probar('baja lógica: no se borra una organización con usuarios', 'rechaza', $q$DELETE FROM central.organizacion WHERE org_id = 2$q$, 'foreign key');
SELECT prueba.probar('un rol con asignaciones no se borra (no arrastra su historial)', 'rechaza', $q$DELETE FROM central.rol WHERE rol_id = 50$q$, 'foreign key');
SELECT prueba.probar('un permiso asignado a roles no se borra', 'rechaza', $q$DELETE FROM central.permiso WHERE permiso_id = 1$q$, 'foreign key');
SELECT prueba.probar('un borrado directo de un administrador, sin dependientes, se permite', 'acepta', $q$DELETE FROM central.aplicacion WHERE codigo = 'minima'$q$);
SELECT prueba.comprobar('auditoría: ese borrado queda registrado con la fila completa',
  $q$SELECT count(*) = 1 FROM central.audit_log WHERE entidad = 'central.aplicacion' AND accion = 'delete' AND datos_antes ->> 'codigo' = 'minima' AND datos_despues IS NULL$q$);

-- refresh rotativo
SELECT prueba.comprobar('rotar: un refresh vigente entrega uno nuevo', $q$SELECT resultado = 'ok' AND token_nuevo IS NOT NULL AND usuario = 10 AND organizacion = 1 FROM oauth.rotar_refresh(1,'r-rotar','r-rotado', now() + interval '1 day')$q$);
SELECT prueba.comprobar('rotar: el nuevo es de la misma familia y el anterior queda usado y enlazado',
  $q$SELECT count(*) = 1 FROM oauth.refresh_token n JOIN oauth.refresh_token v ON v.familia_id = n.familia_id
     WHERE n.valor_hash = 'r-rotado' AND v.valor_hash = 'r-rotar' AND v.usado_en IS NOT NULL AND v.reemplazado_por = n.token_id AND NOT v.revocado$q$);
SELECT prueba.comprobar('rotar: reusar el refresh ya usado se detecta', $q$SELECT resultado = 'reutilizado' FROM oauth.rotar_refresh(1,'r-rotar','r-robado', now() + interval '1 day')$q$);
SELECT prueba.comprobar('rotar: el reuso revocó toda la familia',
  $q$SELECT count(*) = 2 AND bool_and(revocado AND revocado_en IS NOT NULL) FROM oauth.refresh_token WHERE valor_hash IN ('r-rotar','r-rotado')$q$);
SELECT prueba.comprobar('rotar: el reuso no creó ningún refresh nuevo', $q$SELECT count(*) = 0 FROM oauth.refresh_token WHERE valor_hash = 'r-robado'$q$);
SELECT prueba.comprobar('rotar: tras revocar la familia, el refresh nuevo tampoco sirve', $q$SELECT resultado = 'revocado' FROM oauth.rotar_refresh(1,'r-rotado','r-otro', now() + interval '1 day')$q$);
SELECT prueba.comprobar('rotar: un refresh vencido no se rota', $q$SELECT resultado = 'vencido' FROM oauth.rotar_refresh(1,'r-vencido-rot','x', now() + interval '1 day')$q$);
SELECT prueba.comprobar('rotar: el usuario bloqueado no rota', $q$SELECT resultado = 'usuario_inactivo' FROM oauth.rotar_refresh(1,'r-bloqueado','x', now() + interval '1 day')$q$);
SELECT prueba.comprobar('rotar: un refresh desconocido', $q$SELECT resultado = 'invalido' AND token_nuevo IS NULL AND usuario IS NULL FROM oauth.rotar_refresh(1,'nadie','x', now() + interval '1 day')$q$);
SELECT prueba.probar('un refresh sin revocar de una credencial ya revocada', 'acepta',
  $q$INSERT INTO oauth.refresh_token(cliente_id,usuario_id,valor_hash,expira_en) VALUES (4,10,'r-cli-revocado', now() + interval '1 day')$q$);
SELECT prueba.comprobar('rotar: la credencial revocada no rota', $q$SELECT resultado = 'cliente_inactivo' AND token_nuevo IS NULL FROM oauth.rotar_refresh(4,'r-cli-revocado','x', now() + interval '1 day')$q$);
SELECT prueba.probar('un refresh activo de la credencial x4', 'acepta',
  $q$INSERT INTO oauth.refresh_token(cliente_id,usuario_id,valor_hash,expira_en) SELECT cliente_id,10,'r-x4', now() + interval '1 day' FROM oauth.credencial_cliente WHERE client_id = 'x4'$q$);
SELECT prueba.probar('revocar la credencial x4', 'acepta', $q$UPDATE oauth.credencial_cliente SET estado = 'revocado' WHERE client_id = 'x4'$q$);
SELECT prueba.comprobar('revocar una credencial revoca sus refresh tokens', $q$SELECT revocado AND revocado_en IS NOT NULL FROM oauth.refresh_token WHERE valor_hash = 'r-x4'$q$);

-- código de autorización (con PKCE: el verificador de las pruebas son 43 letras «a»; nacen de la sesión de inicio de sesión de la persona 10)
INSERT INTO oauth.sesion(sesion_id,persona_id,expira_en) VALUES ('00000000-0000-0000-0000-000000000010', 10, now() + interval '12 hours');
INSERT INTO oauth.codigo_autorizacion(cliente_id,usuario_id,codigo_hash,redirect_uri,expira_en,code_challenge,sesion_id) VALUES
  (1,10,'c-ok','https://app.test/cb', now() + interval '5 minutes', oauth.pkce_s256(repeat('a',43)), '00000000-0000-0000-0000-000000000010'),
  (1,10,'c-otra','https://app.test/cb', now() + interval '5 minutes', oauth.pkce_s256(repeat('a',43)), '00000000-0000-0000-0000-000000000010'),
  (1,10,'c-noreg','https://otra.test/cb', now() + interval '5 minutes', oauth.pkce_s256(repeat('a',43)), '00000000-0000-0000-0000-000000000010'),
  (1,10,'c-vencido','https://app.test/cb', now() - interval '1 minute', oauth.pkce_s256(repeat('a',43)), '00000000-0000-0000-0000-000000000010');
SELECT prueba.probar('un código de autorización que dura una hora', 'rechaza',
  $q$INSERT INTO oauth.codigo_autorizacion(cliente_id,usuario_id,codigo_hash,redirect_uri,expira_en,code_challenge,sesion_id) VALUES (1,10,'c-largo','https://app.test/cb', now() + interval '1 hour', oauth.pkce_s256(repeat('a',43)), '00000000-0000-0000-0000-000000000010')$q$, 'ck_codigo_vida');
SELECT prueba.probar('un código de autorización con redirect_uri http', 'rechaza',
  $q$INSERT INTO oauth.codigo_autorizacion(cliente_id,usuario_id,codigo_hash,redirect_uri,expira_en,code_challenge,sesion_id) VALUES (1,10,'c-http','http://app.test/cb', now() + interval '5 minutes', oauth.pkce_s256(repeat('a',43)), '00000000-0000-0000-0000-000000000010')$q$, 'ck_codigo_redirect_https');
SELECT prueba.comprobar('canje: con la redirect_uri exacta entrega el usuario',
  $q$SELECT resultado = 'ok' AND usuario = 10 AND organizacion = 1 FROM oauth.codigo_canjear(1,'c-ok','https://app.test/cb',repeat('a',43))$q$);
SELECT prueba.comprobar('canje: el mismo código no se usa dos veces', $q$SELECT resultado = 'usado' FROM oauth.codigo_canjear(1,'c-ok','https://app.test/cb',repeat('a',43))$q$);
SELECT prueba.comprobar('canje: una redirect_uri distinta (aunque sea parecida) se rechaza',
  $q$SELECT resultado = 'redirect_distinta' FROM oauth.codigo_canjear(1,'c-otra','https://app.test/cb/',repeat('a',43))$q$);
SELECT prueba.comprobar('canje: tras un intento con otra redirect_uri el código sigue sin gastarse',
  $q$SELECT resultado = 'ok' FROM oauth.codigo_canjear(1,'c-otra','https://app.test/cb',repeat('a',43))$q$);
SELECT prueba.comprobar('canje: una redirect_uri que la aplicación no registró', $q$SELECT resultado = 'redirect_no_registrada' FROM oauth.codigo_canjear(1,'c-noreg','https://otra.test/cb',repeat('a',43))$q$);
SELECT prueba.comprobar('canje: un código vencido', $q$SELECT resultado = 'vencido' FROM oauth.codigo_canjear(1,'c-vencido','https://app.test/cb',repeat('a',43))$q$);
SELECT prueba.comprobar('canje: un código inexistente', $q$SELECT resultado = 'invalido' FROM oauth.codigo_canjear(1,'no-existe','https://app.test/cb',repeat('a',43))$q$);

-- ── baja de un usuario: se cierran sus sesiones ──
INSERT INTO oauth.refresh_token(cliente_id,usuario_id,valor_hash,expira_en) VALUES (1,20,'de-20', now() + interval '1 day');
INSERT INTO central.dispositivo(usuario_id,plataforma,push_token) VALUES (20,'android','tok-20');
UPDATE central.usuario SET tokens_validos_desde = now() - interval '1 hour' WHERE usuario_id = 20;
UPDATE central.usuario SET estado = 'inactivo' WHERE usuario_id = 20;
SELECT prueba.comprobar('baja: los refresh tokens del usuario quedan revocados',
  $q$SELECT count(*) > 0 AND bool_and(revocado AND revocado_en IS NOT NULL) FROM oauth.refresh_token WHERE usuario_id = 20$q$);
SELECT prueba.comprobar('baja: sus dispositivos quedan desactivados',
  $q$SELECT bool_and(NOT activo AND revocado_en IS NOT NULL) FROM central.dispositivo WHERE usuario_id = 20$q$);
SELECT prueba.comprobar('baja: tokens_validos_desde avanza a ahora (las apps rechazan lo anterior)',
  $q$SELECT tokens_validos_desde > now() - interval '1 minute' FROM central.usuario WHERE usuario_id = 20$q$);
SELECT prueba.comprobar('baja: queda en la auditoría la revocación del refresh token',
  $q$SELECT count(*) >= 1 FROM central.audit_log WHERE entidad = 'oauth.refresh_token' AND accion = 'update' AND org_id = 2$q$);
UPDATE central.usuario SET estado = 'activo' WHERE usuario_id = 20;

-- ── auditoría de asignaciones y revocaciones ──
INSERT INTO oauth.token_revocado(jti,usuario_id,motivo,expira_en) VALUES ('jti-1',10,'baja de empleado', now() + interval '1 hour');
SELECT prueba.comprobar('auditoría: registrar una aplicación queda en audit_log sin su secreto',
  $q$SELECT count(*) >= 1 AND bool_and(NOT (datos_despues ? 'client_secret_hash')) FROM central.audit_log WHERE entidad = 'oauth.credencial_cliente' AND accion = 'insert'$q$);
SELECT prueba.comprobar('auditoría: revocar un token (jti) queda registrado con la organización del usuario',
  $q$SELECT count(*) = 1 FROM central.audit_log WHERE entidad = 'oauth.token_revocado' AND datos_despues ->> 'jti' = 'jti-1' AND org_id = 1$q$);
SELECT prueba.comprobar('auditoría: asignar un rol a un usuario queda registrado',
  $q$SELECT count(*) >= 3 FROM central.audit_log WHERE entidad = 'central.usuario_rol' AND accion = 'insert'$q$);
SELECT prueba.comprobar('auditoría: crear un permiso del catálogo queda registrado',
  $q$SELECT count(*) >= 1 FROM central.audit_log WHERE entidad = 'central.permiso' AND accion = 'insert'$q$);

-- ── acceso: solo central_api; las demás aplicaciones no leen esta base ──
-- jerarquía de módulos (en la aplicación 2, que no tiene módulos, para no alterar los conteos de la 1)
SELECT prueba.probar('módulo raíz y su submódulo', 'acepta',
  $q$INSERT INTO central.modulo(modulo_id,app_id,codigo,nombre) VALUES (201,2,'ventas','Ventas');
     INSERT INTO central.modulo(modulo_id,app_id,modulo_padre_id,codigo,nombre) VALUES (202,2,201,'ventas.pedidos','Pedidos')$q$);
SELECT prueba.probar('un submódulo bajo un módulo que ya tiene acciones', 'rechaza',
  $q$INSERT INTO central.modulo(app_id,modulo_padre_id,codigo,nombre) VALUES (1,1,'inventario.compras','Compras')$q$, 'ya tiene acciones');
SELECT prueba.probar('submódulo con el prefijo de otro módulo', 'rechaza',
  $q$INSERT INTO central.modulo(app_id,modulo_padre_id,codigo,nombre) VALUES (2,201,'flota.camiones','Camiones')$q$, 'empieza con');
SELECT prueba.probar('un submódulo con submódulos (tres niveles)', 'rechaza',
  $q$INSERT INTO central.modulo(app_id,modulo_padre_id,codigo,nombre) VALUES (2,202,'ventas.otro','Otro')$q$, 'dos niveles');
SELECT prueba.probar('un código de tres partes', 'rechaza',
  $q$INSERT INTO central.modulo(app_id,codigo,nombre) VALUES (2,'ventas.pedidos.linea','Línea')$q$, 'ck_modulo_codigo');
SELECT prueba.probar('un código con punto sin módulo padre', 'rechaza',
  $q$INSERT INTO central.modulo(app_id,codigo,nombre) VALUES (2,'ventas.sueltos','Sueltos')$q$, 'ck_modulo_nivel');
SELECT prueba.probar('un módulo sin punto con padre', 'rechaza',
  $q$INSERT INTO central.modulo(app_id,modulo_padre_id,codigo,nombre) VALUES (2,201,'compras','Compras')$q$, 'empieza con');
SELECT prueba.probar('un submódulo cuyo módulo es de otra aplicación', 'rechaza',
  $q$INSERT INTO central.modulo(app_id,modulo_padre_id,codigo,nombre) VALUES (1,201,'ventas.mostrador','Mostrador')$q$, 'fk_modulo_padre');
SELECT prueba.probar('acciones en un módulo que tiene submódulos', 'rechaza',
  $q$INSERT INTO central.accion(modulo_id,codigo,nombre) VALUES (201,'leer','Consultar')$q$, 'tiene submódulos');
SELECT prueba.probar('acción y permiso en el submódulo', 'acepta',
  $q$INSERT INTO central.accion(accion_id,modulo_id,codigo,nombre) VALUES (201,202,'leer','Consultar');
     INSERT INTO central.permiso(permiso_id,modulo_id,accion_id,codigo,descripcion) VALUES (201,202,201,'ventas.pedidos:leer','Consultar pedidos')$q$);
SELECT prueba.probar('cambiar el código de un módulo', 'rechaza',
  $q$UPDATE central.modulo SET codigo = 'comercio' WHERE modulo_id = 201$q$, 'no se cambia');
SELECT prueba.probar('cambiar el nombre de un módulo', 'acepta',
  $q$UPDATE central.modulo SET nombre = 'Ventas y pedidos' WHERE modulo_id = 201$q$);
SELECT prueba.probar('un rol con el permiso del submódulo, para un usuario', 'acepta',
  $q$INSERT INTO central.rol(rol_id,org_id,app_id,nombre) VALUES (53,1,2,'Ventas A');
     INSERT INTO central.rol_permiso(rol_id,permiso_id,app_id) VALUES (53,201,2);
     INSERT INTO central.usuario_rol(usuario_id,rol_id) VALUES (31,53)$q$);
SELECT prueba.comprobar('permisos: el submódulo da su permiso', $q$SELECT count(*) = 1 FROM central.v_permiso_usuario WHERE usuario_id = 31 AND permiso = 'ventas.pedidos:leer'$q$);
SELECT prueba.probar('desactivar el módulo', 'acepta', $q$UPDATE central.modulo SET activo = FALSE WHERE modulo_id = 201$q$);
SELECT prueba.comprobar('permisos: con el módulo inactivo, sus submódulos no dan permisos', $q$SELECT count(*) = 0 FROM central.v_permiso_usuario WHERE usuario_id = 31$q$);
SELECT prueba.comprobar('árbol: el submódulo aparece bajo su módulo y con su permiso',
  $q$SELECT count(*) = 2 AND count(*) FILTER (WHERE submodulo = 'ventas.pedidos' AND modulo = 'ventas' AND permisos = 1) = 1
        AND count(*) FILTER (WHERE submodulo IS NULL AND modulo = 'ventas' AND permisos = 0) = 1
     FROM central.v_modulo_arbol WHERE app_id = 2$q$);

-- vigencia de las asignaciones (módulo 201 / permiso 201 de arriba; roles 54 y 55 nuevos)
SELECT prueba.comprobar('la asignación nace vigente y con quién la otorgó',
  $q$SELECT vigente_hasta IS NULL AND otorgado_por = 1 FROM central.usuario_rol WHERE usuario_id = 10 AND rol_id = 50$q$);
SELECT prueba.probar('reactivar el módulo y armar roles con fechas', 'acepta',
  $q$UPDATE central.modulo SET activo = TRUE WHERE modulo_id = 201;
     INSERT INTO central.rol(rol_id,org_id,app_id,nombre) VALUES (54,1,2,'Histórico A'),(55,1,1,'Futuro A');
     INSERT INTO central.rol_permiso(rol_id,permiso_id,app_id,vigente_desde) VALUES (54,201,2,'2026-01-01');
     INSERT INTO central.rol_permiso(rol_id,permiso_id,app_id,vigente_desde) VALUES (55,2,1,'2026-01-01');
     INSERT INTO central.usuario_rol(usuario_id,rol_id,vigente_desde,vigente_hasta) VALUES (31,54,'2026-01-01','2026-04-01');
     INSERT INTO central.usuario_rol(usuario_id,rol_id,vigente_desde) VALUES (31,55, now() + interval '1 day')$q$);
SELECT prueba.comprobar('historial: el 5 de marzo tenía el permiso por el rol histórico',
  $q$SELECT count(*) = 1 FROM central.v_permiso_historial WHERE usuario_id = 31 AND rol = 'Histórico A' AND permiso = 'ventas.pedidos:leer'
        AND vigente_desde <= '2026-03-05' AND (vigente_hasta IS NULL OR vigente_hasta > '2026-03-05')$q$);
SELECT prueba.comprobar('historial: el 1 de mayo ya no lo tenía por ese rol',
  $q$SELECT count(*) = 0 FROM central.v_permiso_historial WHERE usuario_id = 31 AND rol = 'Histórico A'
        AND vigente_desde <= '2026-05-01' AND (vigente_hasta IS NULL OR vigente_hasta > '2026-05-01')$q$);
SELECT prueba.comprobar('historial: guarda la ventana común y a quién se le debe la asignación',
  $q$SELECT vigente_desde = '2026-01-01' AND vigente_hasta = '2026-04-01' AND rol_otorgado_por = 1 FROM central.v_permiso_historial WHERE usuario_id = 31 AND rol = 'Histórico A'$q$);
SELECT prueba.comprobar('permisos: un rol ya cerrado no da permisos hoy',
  $q$SELECT count(*) = 1 AND bool_and(permiso = 'ventas.pedidos:leer') FROM central.v_permiso_usuario WHERE usuario_id = 31$q$);
SELECT prueba.comprobar('permisos: una asignación que empieza mañana todavía no da el suyo',
  $q$SELECT count(*) = 0 FROM central.v_permiso_usuario WHERE usuario_id = 31 AND permiso = 'flota:leer'$q$);
SELECT prueba.probar('cerrar la asignación del rol 53', 'acepta',
  $q$UPDATE central.usuario_rol SET vigente_hasta = now() WHERE usuario_id = 31 AND rol_id = 53$q$);
SELECT prueba.comprobar('permisos: al cerrar el último rol vigente ya no queda ninguno',
  $q$SELECT count(*) = 0 FROM central.v_permiso_usuario WHERE usuario_id = 31$q$);
SELECT prueba.comprobar('revisión de accesos: solo lista los roles vigentes',
  $q$SELECT roles IS NULL FROM central.v_revision_accesos WHERE usuario_id = 31$q$);
SELECT prueba.probar('la misma asignación vigente dos veces', 'rechaza',
  $q$INSERT INTO central.usuario_rol(usuario_id,rol_id) VALUES (31,55)$q$, 'uq_usuario_rol_vigente');
SELECT prueba.probar('volver a asignar un rol que ya se cerró', 'acepta',
  $q$INSERT INTO central.usuario_rol(usuario_id,rol_id) VALUES (31,53)$q$);
SELECT prueba.probar('el mismo permiso vigente dos veces en un rol', 'rechaza',
  $q$INSERT INTO central.rol_permiso(rol_id,permiso_id,app_id) VALUES (54,201,2)$q$, 'uq_rol_permiso_vigente');
SELECT prueba.probar('una vigencia que termina antes de empezar', 'rechaza',
  $q$INSERT INTO central.usuario_rol(usuario_id,rol_id,vigente_desde,vigente_hasta) VALUES (20,52,'2026-05-01','2026-04-01')$q$, 'ck_usuario_rol_vigencia');
SELECT prueba.comprobar('auditoría: el cierre de una asignación guarda el antes y el después',
  $q$SELECT count(*) >= 1 FROM central.audit_log WHERE entidad = 'central.usuario_rol' AND accion = 'update'
        AND datos_antes ->> 'vigente_hasta' IS NULL AND datos_despues ->> 'vigente_hasta' IS NOT NULL$q$);

-- versiones de la aplicación 1 (la 2 solo tiene una, para probar que no se mezclan)
SELECT prueba.probar('registrar las versiones 1.0.0, 1.1.0, 2.0.0, 2.1.0 y la 1.0.0 de otra aplicación', 'acepta',
  $q$INSERT INTO central.aplicacion_version(version_id,app_id,mayor,menor,parche,estado) VALUES
     (301,1,1,0,0,'vigente'),(302,1,1,1,0,'obsoleta'),(303,1,2,0,0,'vigente'),(304,1,2,1,0,'bloqueada'),(305,2,1,0,0,'vigente')$q$);
SELECT prueba.comprobar('versión: el texto 2.1.0 se arma solo', $q$SELECT version = '2.1.0' FROM central.aplicacion_version WHERE version_id = 304$q$);
SELECT prueba.probar('la misma versión dos veces en una aplicación', 'rechaza',
  $q$INSERT INTO central.aplicacion_version(app_id,mayor,menor,parche) VALUES (1,2,0,0)$q$, 'uq_aplicacion_version');
SELECT prueba.probar('una versión con un número negativo', 'rechaza',
  $q$INSERT INTO central.aplicacion_version(app_id,mayor,menor,parche) VALUES (1,2,-1,0)$q$, 'ck_version_menor');
SELECT prueba.probar('una versión con un estado que no está en el catálogo', 'rechaza',
  $q$INSERT INTO central.aplicacion_version(app_id,mayor,menor,parche,estado) VALUES (1,3,0,0,'beta')$q$, 'estado_fkey');
SELECT prueba.probar('la versión mínima de una aplicación no puede ser de otra', 'rechaza',
  $q$UPDATE central.aplicacion SET version_minima_id = 305 WHERE app_id = 1$q$, 'fk_aplicacion_version_minima');
SELECT prueba.probar('exigir actualización sin haber fijado una versión mínima', 'rechaza',
  $q$UPDATE central.aplicacion SET actualizacion_obligatoria = TRUE WHERE app_id = 2$q$, 'ck_aplicacion_obligatoria');
SELECT prueba.probar('fijar la versión mínima 2.0.0 y exigir actualizar', 'acepta',
  $q$UPDATE central.aplicacion SET version_minima_id = 303, actualizacion_obligatoria = TRUE WHERE app_id = 1$q$);
SELECT prueba.comprobar('evaluar: la mínima está bien', $q$SELECT app.version_evaluar(1,2,0,0) = 'ok'$q$);
SELECT prueba.comprobar('evaluar: por debajo de la mínima y obligatorio', $q$SELECT app.version_evaluar(1,1,0,0) = 'actualizar_obligatorio'$q$);
SELECT prueba.comprobar('evaluar: por debajo de la mínima pesa más que obsoleta', $q$SELECT app.version_evaluar(1,1,1,0) = 'actualizar_obligatorio'$q$);
SELECT prueba.comprobar('evaluar: una versión bloqueada', $q$SELECT app.version_evaluar(1,2,1,0) = 'bloqueada'$q$);
SELECT prueba.comprobar('evaluar: una versión que no está registrada', $q$SELECT app.version_evaluar(1,9,9,9) = 'desconocida'$q$);
SELECT prueba.comprobar('evaluar: una aplicación que no existe', $q$SELECT app.version_evaluar(999,1,0,0) IS NULL$q$);
SELECT prueba.comprobar('evaluar: las versiones de una aplicación no valen para otra', $q$SELECT app.version_evaluar(2,2,0,0) = 'desconocida' AND app.version_evaluar(2,1,0,0) = 'ok'$q$);
SELECT prueba.probar('quitar la obligación y registrar una versión obsoleta por encima de la mínima', 'acepta',
  $q$UPDATE central.aplicacion SET actualizacion_obligatoria = FALSE WHERE app_id = 1;
     INSERT INTO central.aplicacion_version(version_id,app_id,mayor,menor,parche,estado) VALUES (306,1,2,0,1,'obsoleta')$q$);
SELECT prueba.comprobar('evaluar: por debajo de la mínima sin obligación solo sugiere', $q$SELECT app.version_evaluar(1,1,0,0) = 'actualizar_sugerido'$q$);
SELECT prueba.comprobar('evaluar: una versión obsoleta sugiere actualizar', $q$SELECT app.version_evaluar(1,2,0,1) = 'actualizar_sugerido'$q$);
SELECT prueba.probar('bloquear la versión 1.1.0', 'acepta', $q$UPDATE central.aplicacion_version SET estado = 'bloqueada' WHERE version_id = 302$q$);
SELECT prueba.comprobar('evaluar: la versión recién bloqueada', $q$SELECT app.version_evaluar(1,1,1,0) = 'bloqueada'$q$);
SELECT prueba.comprobar('auditoría: bloquear una versión guarda el antes y el después',
  $q$SELECT count(*) = 1 FROM central.audit_log WHERE entidad = 'central.aplicacion_version' AND accion = 'update'
        AND datos_antes ->> 'estado' = 'obsoleta' AND datos_despues ->> 'estado' = 'bloqueada'$q$);
SELECT prueba.probar('la versión desplegada en un entorno', 'acepta',
  $q$UPDATE oauth.credencial_cliente SET version_desplegada_id = 303 WHERE cliente_id = 1$q$);
SELECT prueba.probar('desplegar en un entorno una versión de otra aplicación', 'rechaza',
  $q$UPDATE oauth.credencial_cliente SET version_desplegada_id = 305 WHERE cliente_id = 1$q$, 'fk_cliente_version');

-- versión del catálogo de permisos (aplicación 2: permiso 201 existe del 1 de enero al 1 de mayo; el 202, desde el 15 de mayo)
SELECT prueba.probar('permisos con vigencia y dos versiones del catálogo', 'acepta',
  $q$UPDATE central.permiso SET vigente_desde = '2026-01-01', vigente_hasta = '2026-05-01' WHERE permiso_id = 201;
     INSERT INTO central.accion(accion_id,modulo_id,codigo,nombre) VALUES (202,202,'crear','Crear');
     INSERT INTO central.permiso(permiso_id,modulo_id,accion_id,codigo,descripcion,vigente_desde) VALUES (202,202,202,'ventas.pedidos:crear','Crear pedidos','2026-05-15');
     INSERT INTO central.catalogo_version(app_id,numero,publicada_en) VALUES (2,1,'2026-03-01'),(2,2,'2026-06-01')$q$);
SELECT prueba.comprobar('catálogo: la versión 1 tenía leer y la 2 tiene crear (el retirado ya no está)',
  $q$SELECT count(*) = 2 AND count(*) FILTER (WHERE numero = 1 AND permiso = 'ventas.pedidos:leer') = 1
        AND count(*) FILTER (WHERE numero = 2 AND permiso = 'ventas.pedidos:crear') = 1
     FROM central.v_catalogo_permiso WHERE app_id = 2$q$);
SELECT prueba.probar('dos veces la misma versión del catálogo', 'rechaza',
  $q$INSERT INTO central.catalogo_version(app_id,numero) VALUES (2,2)$q$, 'uq_catalogo_version');
SELECT prueba.probar('una versión del catálogo con número 0', 'rechaza',
  $q$INSERT INTO central.catalogo_version(app_id,numero) VALUES (2,0)$q$, 'ck_catalogo_numero');
SELECT prueba.probar('un permiso que termina antes de empezar', 'rechaza',
  $q$UPDATE central.permiso SET vigente_hasta = '2025-01-01' WHERE permiso_id = 202$q$, 'ck_permiso_vigencia');
SELECT prueba.probar('retirar un permiso que un rol tiene asignado', 'acepta',
  $q$UPDATE central.permiso SET vigente_hasta = now() WHERE permiso_id = 1$q$);
SELECT prueba.comprobar('permisos: un permiso retirado ya no da acceso', $q$SELECT count(*) = 0 FROM central.v_permiso_usuario WHERE usuario_id = 10$q$);
SELECT prueba.probar('volver a dejar vigente ese permiso', 'acepta', $q$UPDATE central.permiso SET vigente_hasta = NULL WHERE permiso_id = 1$q$);
SELECT prueba.comprobar('permisos: vuelve a dar acceso', $q$SELECT count(*) = 1 FROM central.v_permiso_usuario WHERE usuario_id = 10$q$);

-- identificador público (uuid)
SELECT prueba.comprobar('uuid: cada fila de organización, persona, usuario, aplicación y rol nace con el suyo, distinto',
  $q$SELECT (SELECT count(DISTINCT uuid) = count(*) FROM central.organizacion) AND (SELECT count(DISTINCT uuid) = count(*) FROM central.persona)
        AND (SELECT count(DISTINCT uuid) = count(*) FROM central.usuario)      AND (SELECT count(DISTINCT uuid) = count(*) FROM central.aplicacion)
        AND (SELECT count(DISTINCT uuid) = count(*) FROM central.rol)$q$);
SELECT prueba.probar('un uuid repetido en personas', 'rechaza',
  $q$INSERT INTO central.persona(uuid,tipo_documento,documento,nombres,email) SELECT uuid,'cedula','1399999999','Copia','copia@x.ec' FROM central.persona LIMIT 1$q$, 'uq_persona_uuid');
SELECT prueba.probar('una fila sin uuid', 'rechaza',
  $q$INSERT INTO central.rol(uuid,app_id,nombre) VALUES (NULL,1,'sin uuid')$q$, 'not-null');

-- aplicación -> rol -> permiso
SELECT prueba.comprobar('el permiso toma la aplicación de su módulo (no la pone quien lo crea)',
  $q$SELECT (SELECT app_id FROM central.permiso WHERE permiso_id = 1) = 1 AND (SELECT app_id FROM central.permiso WHERE permiso_id = 201) = 2$q$);
SELECT prueba.probar('un rol sin aplicación', 'rechaza', $q$INSERT INTO central.rol(nombre) VALUES ('sin app')$q$, 'not-null');
SELECT prueba.probar('un rol de una aplicación que no existe', 'rechaza', $q$INSERT INTO central.rol(app_id,nombre) VALUES (999,'fantasma')$q$, 'rol_app_id_fkey');
SELECT prueba.probar('darle a un rol de la aplicación 1 un permiso de la aplicación 2', 'rechaza',
  $q$INSERT INTO central.rol_permiso(rol_id,permiso_id,app_id) VALUES (50,201,1)$q$, 'fk_rol_permiso_permiso');
SELECT prueba.probar('declarar la aplicación 2 para un rol de la aplicación 1', 'rechaza',
  $q$INSERT INTO central.rol_permiso(rol_id,permiso_id,app_id) VALUES (50,201,2)$q$, 'fk_rol_permiso_rol');
SELECT prueba.probar('el mismo nombre de rol en la misma organización pero en otra aplicación', 'acepta',
  $q$INSERT INTO central.rol(org_id,app_id,nombre) VALUES (1,2,'Jefe A')$q$);
SELECT prueba.probar('el mismo nombre de rol en la misma organización y la misma aplicación', 'rechaza',
  $q$INSERT INTO central.rol(org_id,app_id,nombre) VALUES (1,2,'Jefe A')$q$, 'uq_rol_nombre');
SELECT prueba.probar('mover un módulo con permisos a otra aplicación', 'rechaza',
  $q$UPDATE central.modulo SET app_id = 1 WHERE modulo_id = 202$q$, 'foreign key');
SELECT prueba.comprobar('el permiso de un rol sigue dando acceso solo en su aplicación',
  $q$SELECT count(*) = 1 AND bool_and(app_id = 1) FROM central.v_permiso_usuario WHERE usuario_id = 10$q$);

-- bitácora de sesión: catálogo cerrado y registro con app.evento_registrar
SELECT prueba.comprobar('bitácora: el catálogo trae los tipos de evento', $q$SELECT count(*) = 11 AND bool_or(codigo = 'login') AND bool_or(codigo = 'mfa_activado') FROM central.cat_tipo_evento$q$);
SELECT prueba.probar('un evento con un tipo que no está en el catálogo', 'rechaza',
  $q$INSERT INTO central.usuario_evento(usuario_id,tipo) VALUES (10,'inicio_de_sesion_raro')$q$, 'usuario_evento_tipo_fkey');
SELECT prueba.probar('un evento de una aplicación que no existe', 'rechaza',
  $q$INSERT INTO central.usuario_evento(usuario_id,tipo,app_id) VALUES (10,'login',999)$q$, 'usuario_evento_app_id_fkey');
SELECT prueba.comprobar('bitácora: registrar un inicio de sesión devuelve el id del evento',
  $q$SELECT app.evento_registrar('login', 10, 1, '00000000-0000-0000-0000-000000000010', '10.0.0.5', 'Firefox') IS NOT NULL$q$);
SELECT prueba.comprobar('bitácora: el evento guarda la aplicación, la sesión y la dirección',
  $q$SELECT count(*) = 1 FROM central.usuario_evento WHERE sesion_id = '00000000-0000-0000-0000-000000000010' AND app_id = 1 AND tipo = 'login' AND host(ip) = '10.0.0.5' AND user_agent = 'Firefox'$q$);
SELECT prueba.comprobar('bitácora: un intento fallido de alguien no identificado', $q$SELECT app.evento_registrar('login_fallido', NULL, 1) IS NOT NULL$q$);
SELECT prueba.probar('registrar con la función un tipo desconocido', 'rechaza', $q$SELECT app.evento_registrar('hackeo', 10)$q$, 'usuario_evento_tipo_fkey');
SELECT prueba.comprobar('revisión de accesos: el último ingreso sale de los eventos login', $q$SELECT ultimo_ingreso IS NOT NULL FROM central.v_revision_accesos WHERE usuario_id = 10$q$);

-- ── contraseñas robustas y recuperación (persona 30, la que tiene cuentas en dos organizaciones) ──
SELECT prueba.probar('menos de 3 intentos de contraseña permitidos', 'rechaza',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('login_intentos_max','2','int')$q$, 'ck_parametro_limites');
SELECT prueba.probar('un largo mínimo de contraseña de 4', 'rechaza',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('clave_largo_minimo','4','int')$q$, 'ck_parametro_limites');
SELECT prueba.probar('recordar 30 contraseñas anteriores', 'rechaza',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('clave_historial','30','int')$q$, 'ck_parametro_limites');
SELECT prueba.probar('un bloqueo con un número enorme de minutos', 'rechaza',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('login_bloqueo_minutos','99999999999','int')$q$, 'ck_parametro_limites');
SELECT prueba.probar('intentos de contraseña que no son un número', 'rechaza',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('login_intentos_max','muchos','string')$q$, 'ck_parametro_limites');
SELECT prueba.probar('parámetros de contraseñas dentro de los límites', 'acepta',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('login_intentos_max','5','int'),('clave_largo_minimo','10','int'),('clave_historial','5','int')$q$);
SELECT prueba.comprobar('login: sin intentos fallidos la cuenta no está bloqueada, y trae persona y marca de cambio',
  $q$SELECT count(*) = 2 AND bool_and(bloqueada_hasta IS NULL) AND bool_and(persona_id = 30) AND bool_and(NOT debe_cambiar) FROM app.login_buscar('multi@x.ec')$q$);
SELECT prueba.comprobar('intento fallido 1: no bloquea', $q$SELECT app.login_fallido(30) IS NULL$q$);
SELECT prueba.comprobar('intento fallido 2: no bloquea', $q$SELECT app.login_fallido(30) IS NULL$q$);
SELECT prueba.comprobar('intento fallido 3: no bloquea', $q$SELECT app.login_fallido(30) IS NULL$q$);
SELECT prueba.comprobar('intento fallido 4: no bloquea', $q$SELECT app.login_fallido(30) IS NULL$q$);
SELECT prueba.comprobar('se cuentan 4 intentos y no hay bloqueo', $q$SELECT intentos_fallidos = 4 AND bloqueada_hasta IS NULL FROM central.credencial WHERE persona_id = 30$q$);
SELECT prueba.comprobar('intento fallido 5: bloquea 15 minutos', $q$SELECT app.login_fallido(30) BETWEEN now() + interval '14 minutes' AND now() + interval '16 minutes'$q$);
SELECT prueba.comprobar('login: informa hasta cuándo está bloqueada', $q$SELECT count(*) = 2 AND bool_and(bloqueada_hasta > now()) FROM app.login_buscar('multi@x.ec')$q$);
SELECT prueba.probar('subir el bloqueo a 30 minutos', 'acepta',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('login_bloqueo_minutos','30','int')$q$);
SELECT prueba.comprobar('insistir con la cuenta ya bloqueada no alarga el bloqueo (sigue en 15, no pasa a 30)',
  $q$SELECT app.login_fallido(30) BETWEEN now() + interval '14 minutes' AND now() + interval '16 minutes'$q$);
SELECT prueba.probar('vence el bloqueo', 'acepta', $q$UPDATE central.credencial SET bloqueada_hasta = now() - interval '1 minute' WHERE persona_id = 30$q$);
SELECT prueba.comprobar('con el bloqueo vencido, el login ya no lo informa', $q$SELECT bool_and(bloqueada_hasta IS NULL) FROM app.login_buscar('multi@x.ec')$q$);
SELECT prueba.comprobar('con el bloqueo vencido, un fallo empieza la cuenta de nuevo', $q$SELECT app.login_fallido(30) IS NULL$q$);
SELECT prueba.comprobar('la cuenta de intentos volvió a 1', $q$SELECT intentos_fallidos = 1 AND bloqueada_hasta IS NULL FROM central.credencial WHERE persona_id = 30$q$);
SELECT prueba.probar('ingreso correcto', 'acepta', $q$SELECT app.login_exitoso(30)$q$);
SELECT prueba.comprobar('un ingreso correcto borra los intentos', $q$SELECT intentos_fallidos = 0 AND bloqueada_hasta IS NULL FROM central.credencial WHERE persona_id = 30$q$);
SELECT prueba.comprobar('los intentos fallidos no llenan la auditoría',
  $q$SELECT count(*) = 0 FROM central.audit_log WHERE entidad = 'central.credencial' AND accion = 'update' AND datos_despues ->> 'persona_id' = '30'$q$);
SELECT prueba.probar('un refresh token abierto de la cuenta 31', 'acepta',
  $q$INSERT INTO oauth.refresh_token(cliente_id,usuario_id,valor_hash,expira_en) VALUES (1,31,'r-clave-31', now() + interval '1 day')$q$);
SELECT prueba.comprobar('cambiar la contraseña', $q$SELECT app.clave_cambiar(30, '$2b$10$nueva1')$q$);
SELECT prueba.comprobar('la contraseña anterior queda en el historial', $q$SELECT count(*) = 1 AND bool_and(hash_password = '$2b$10$hash') FROM central.credencial_historial WHERE persona_id = 30$q$);
SELECT prueba.comprobar('la nueva queda puesta y sin marca de cambio', $q$SELECT hash_password = '$2b$10$nueva1' AND NOT debe_cambiar AND intentos_fallidos = 0 FROM central.credencial WHERE persona_id = 30$q$);
SELECT prueba.comprobar('cambiar la contraseña revoca sus refresh tokens', $q$SELECT revocado AND revocado_en IS NOT NULL FROM oauth.refresh_token WHERE valor_hash = 'r-clave-31'$q$);
SELECT prueba.comprobar('y las aplicaciones rechazan los access tokens anteriores', $q$SELECT bool_and(tokens_validos_desde >= now()) FROM central.usuario WHERE persona_id = 30$q$);
SELECT prueba.comprobar('cambiarla marcándola temporal (debe cambiarla al entrar)', $q$SELECT app.clave_cambiar(30, '$2b$10$nueva2', true)$q$);
SELECT prueba.comprobar('el login informa que debe cambiarla', $q$SELECT bool_and(debe_cambiar) FROM app.login_buscar('multi@x.ec')$q$);
SELECT prueba.comprobar('historial: la actual y las anteriores, la más reciente primero',
  $q$SELECT array_agg(h) = ARRAY['$2b$10$nueva2', '$2b$10$nueva1', '$2b$10$hash'] FROM app.clave_historial(30, 5) AS h$q$);
SELECT prueba.comprobar('historial: pedir solo 1 anterior', $q$SELECT count(*) = 2 FROM app.clave_historial(30, 1)$q$);
SELECT prueba.comprobar('cambiar la contraseña de una persona sin credencial', $q$SELECT app.clave_cambiar(999, 'x') = false$q$);

SELECT prueba.comprobar('enlace: crear uno de recuperación', $q$SELECT app.token_accion_crear(30, 'recuperacion', 'h-rec-1', now() + interval '1 hour') IS NOT NULL$q$);
SELECT prueba.comprobar('enlace: crear otro del mismo tipo', $q$SELECT app.token_accion_crear(30, 'recuperacion', 'h-rec-2', now() + interval '1 hour') IS NOT NULL$q$);
SELECT prueba.comprobar('enlace: el anterior quedó anulado', $q$SELECT app.token_accion_canjear('recuperacion', 'h-rec-1') IS NULL$q$);
SELECT prueba.comprobar('enlace: el nuevo sirve y devuelve la persona', $q$SELECT app.token_accion_canjear('recuperacion', 'h-rec-2') = 30$q$);
SELECT prueba.comprobar('enlace: no se puede usar dos veces', $q$SELECT app.token_accion_canjear('recuperacion', 'h-rec-2') IS NULL$q$);
SELECT prueba.comprobar('enlace: uno de invitación', $q$SELECT app.token_accion_crear(30, 'invitacion', 'h-inv', now() + interval '1 hour') IS NOT NULL$q$);
SELECT prueba.comprobar('enlace: no sirve para otro tipo', $q$SELECT app.token_accion_canjear('recuperacion', 'h-inv') IS NULL$q$);
SELECT prueba.comprobar('enlace: uno ya vencido', $q$SELECT app.token_accion_crear(30, 'recuperacion', 'h-venc', now() - interval '1 minute') IS NOT NULL$q$);
SELECT prueba.comprobar('enlace: el vencido no sirve', $q$SELECT app.token_accion_canjear('recuperacion', 'h-venc') IS NULL$q$);
SELECT prueba.comprobar('enlace: una persona que no existe', $q$SELECT app.token_accion_crear(999, 'recuperacion', 'h-x', now() + interval '1 hour') IS NULL$q$);
SELECT prueba.probar('enlace: un tipo que no está en el catálogo', 'rechaza',
  $q$SELECT app.token_accion_crear(30, 'hackeo', 'h-y', now() + interval '1 hour')$q$, 'token_accion_tipo_fkey');
SELECT prueba.probar('enlace: que vive 48 horas', 'rechaza',
  $q$INSERT INTO central.token_accion(persona_id,tipo,valor_hash,expira_en,email_destino) VALUES (30,'recuperacion','h-largo', now() + interval '48 hours','multi@x.ec')$q$, 'ck_token_accion_vida');
SELECT prueba.comprobar('enlace de verificación: crearlo', $q$SELECT app.token_accion_crear(30, 'verificacion_email', 'h-ver-1', now() + interval '1 hour') IS NOT NULL$q$);
SELECT prueba.comprobar('enlace de verificación: usarlo', $q$SELECT app.token_accion_canjear('verificacion_email', 'h-ver-1') = 30$q$);
SELECT prueba.comprobar('el correo queda verificado', $q$SELECT email_verificado_en IS NOT NULL FROM central.persona WHERE persona_id = 30$q$);
SELECT prueba.probar('la persona cambia su correo', 'acepta', $q$UPDATE central.persona SET email = 'multi2@x.ec' WHERE persona_id = 30$q$);
SELECT prueba.comprobar('cambiar el correo borra la verificación', $q$SELECT email_verificado_en IS NULL FROM central.persona WHERE persona_id = 30$q$);
SELECT prueba.comprobar('un enlace mandado al correo nuevo', $q$SELECT app.token_accion_crear(30, 'verificacion_email', 'h-ver-2', now() + interval '1 hour') IS NOT NULL$q$);
SELECT prueba.probar('la persona vuelve a cambiar el correo', 'acepta', $q$UPDATE central.persona SET email = 'multi@x.ec' WHERE persona_id = 30$q$);
SELECT prueba.comprobar('ese enlace ya no verifica el correo actual (cambió desde que se mandó)',
  $q$SELECT app.token_accion_canjear('verificacion_email', 'h-ver-2') = 30$q$);
SELECT prueba.comprobar('…y el correo sigue sin verificar', $q$SELECT email_verificado_en IS NULL FROM central.persona WHERE persona_id = 30$q$);

-- ── segundo factor (persona 30; usuario 31 es su cuenta en la organización 1) ──
SELECT prueba.comprobar('mfa: sin factor, la persona no tiene segundo factor', $q$SELECT NOT app.mfa_activa(30)$q$);
SELECT prueba.probar('registrar un factor TOTP (todavía sin confirmar)', 'acepta',
  $q$INSERT INTO central.factor_mfa(persona_id,secreto_cifrado) VALUES (30,'cifrado-abc')$q$);
SELECT prueba.comprobar('mfa: sin confirmar no cuenta como segundo factor', $q$SELECT NOT app.mfa_activa(30)$q$);
SELECT prueba.probar('confirmar el factor', 'acepta', $q$UPDATE central.factor_mfa SET confirmado_en = now(), ultimo_paso = 100 WHERE persona_id = 30$q$);
SELECT prueba.comprobar('mfa: confirmado, la persona lo tiene', $q$SELECT app.mfa_activa(30)$q$);
SELECT prueba.probar('un segundo factor activo para la misma persona', 'rechaza',
  $q$INSERT INTO central.factor_mfa(persona_id,secreto_cifrado) VALUES (30,'otro-secreto')$q$, 'uq_factor_mfa_activo');
SELECT prueba.probar('un factor de un tipo que no existe (sms)', 'rechaza',
  $q$INSERT INTO central.factor_mfa(persona_id,tipo,secreto_cifrado,activo) VALUES (30,'sms','x',false)$q$, 'ck_factor_mfa_tipo');
SELECT prueba.probar('un factor viejo desactivado sí puede coexistir', 'acepta',
  $q$INSERT INTO central.factor_mfa(persona_id,secreto_cifrado,activo) VALUES (30,'viejo',false)$q$);
SELECT prueba.comprobar('mfa: la revisión de accesos muestra quién lo tiene',
  $q$SELECT (SELECT mfa_activo FROM central.v_revision_accesos WHERE usuario_id = 31) AND NOT (SELECT mfa_activo FROM central.v_revision_accesos WHERE usuario_id = 10)$q$);
SELECT prueba.comprobar('auditoría: el alta del factor no guarda el secreto',
  $q$SELECT count(*) >= 1 AND bool_and(NOT (datos_despues ? 'secreto_cifrado')) FROM central.audit_log WHERE entidad = 'central.factor_mfa' AND accion = 'insert'$q$);
SELECT prueba.probar('cada código aceptado sube el último paso', 'acepta', $q$UPDATE central.factor_mfa SET ultimo_paso = 101 WHERE persona_id = 30 AND activo$q$);
SELECT prueba.comprobar('auditoría: subir el último paso no llena el registro (solo cuenta un cambio real)',
  $q$SELECT count(*) = 0 FROM central.audit_log WHERE entidad = 'central.factor_mfa' AND accion = 'update' AND datos_despues ->> 'ultimo_paso' = '101'$q$);
SELECT prueba.probar('desactivar el factor', 'acepta', $q$UPDATE central.factor_mfa SET activo = false WHERE persona_id = 30 AND secreto_cifrado = 'cifrado-abc'$q$);
SELECT prueba.comprobar('mfa: desactivado, la persona ya no lo tiene', $q$SELECT NOT app.mfa_activa(30)$q$);
SELECT prueba.comprobar('auditoría: desactivarlo sí queda registrado',
  $q$SELECT count(*) = 1 FROM central.audit_log WHERE entidad = 'central.factor_mfa' AND accion = 'update' AND datos_despues ->> 'activo' = 'false'$q$);
SELECT prueba.probar('códigos de respaldo', 'acepta',
  $q$INSERT INTO central.mfa_codigo_recuperacion(persona_id,codigo_hash) VALUES (30,'rc-1'),(30,'rc-2')$q$);
SELECT prueba.probar('el mismo código de respaldo dos veces', 'rechaza',
  $q$INSERT INTO central.mfa_codigo_recuperacion(persona_id,codigo_hash) VALUES (30,'rc-1')$q$, 'uq_mfa_recuperacion');
SELECT prueba.comprobar('un código de respaldo se gasta una sola vez (UPDATE ... WHERE usado_en IS NULL)',
  $q$WITH u AS (UPDATE central.mfa_codigo_recuperacion SET usado_en = now() WHERE persona_id = 30 AND codigo_hash = 'rc-1' AND usado_en IS NULL RETURNING 1) SELECT count(*) = 1 FROM u$q$);
SELECT prueba.comprobar('…y el segundo intento con el mismo no encuentra nada',
  $q$WITH u AS (UPDATE central.mfa_codigo_recuperacion SET usado_en = now() WHERE persona_id = 30 AND codigo_hash = 'rc-1' AND usado_en IS NULL RETURNING 1) SELECT count(*) = 0 FROM u$q$);
SELECT prueba.comprobar('bitácora: registrar la activación del segundo factor', $q$SELECT app.evento_registrar('mfa_activado', 31, 1) IS NOT NULL$q$);

-- ── autenticación completa: PKCE, sesiones de SSO, clientes públicos y claves de firma ──
SELECT prueba.comprobar('PKCE: el vector de prueba oficial del RFC 7636 (apéndice B)',
  $q$SELECT oauth.pkce_s256('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk') = 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM'$q$);
SELECT prueba.comprobar('PKCE: un verificador demasiado corto no vale', $q$SELECT oauth.pkce_s256('corto') IS NULL$q$);
SELECT prueba.comprobar('PKCE: un verificador con caracteres no permitidos no vale', $q$SELECT oauth.pkce_s256(repeat('a', 42) || '*') IS NULL$q$);
SELECT prueba.probar('un código sin challenge PKCE', 'rechaza',
  $q$INSERT INTO oauth.codigo_autorizacion(cliente_id,usuario_id,codigo_hash,redirect_uri,expira_en,sesion_id) VALUES (1,10,'c-sin','https://app.test/cb', now() + interval '5 minutes', '00000000-0000-0000-0000-000000000010')$q$, 'not-null');
SELECT prueba.probar('un challenge que no tiene el formato de un SHA-256', 'rechaza',
  $q$INSERT INTO oauth.codigo_autorizacion(cliente_id,usuario_id,codigo_hash,redirect_uri,expira_en,code_challenge,sesion_id) VALUES (1,10,'c-mal','https://app.test/cb', now() + interval '5 minutes', 'corto', '00000000-0000-0000-0000-000000000010')$q$, 'ck_codigo_challenge');
SELECT prueba.probar('un método PKCE «plain» (solo se acepta S256)', 'rechaza',
  $q$INSERT INTO oauth.codigo_autorizacion(cliente_id,usuario_id,codigo_hash,redirect_uri,expira_en,code_challenge,code_challenge_method,sesion_id) VALUES (1,10,'c-plain','https://app.test/cb', now() + interval '5 minutes', oauth.pkce_s256(repeat('a',43)), 'plain', '00000000-0000-0000-0000-000000000010')$q$, 'ck_codigo_metodo');
SELECT prueba.probar('un código sin sesión de inicio de sesión', 'rechaza',
  $q$INSERT INTO oauth.codigo_autorizacion(cliente_id,usuario_id,codigo_hash,redirect_uri,expira_en,code_challenge) VALUES (1,10,'c-nosesion','https://app.test/cb', now() + interval '5 minutes', oauth.pkce_s256(repeat('a',43)))$q$, 'not-null');
SELECT prueba.probar('códigos para probar el verificador y la sesión', 'acepta',
  $q$INSERT INTO oauth.sesion(sesion_id,persona_id,expira_en) VALUES ('00000000-0000-0000-0000-000000000011', 10, now() + interval '12 hours'), ('00000000-0000-0000-0000-000000000012', 10, now() + interval '12 hours');
     INSERT INTO oauth.codigo_autorizacion(cliente_id,usuario_id,codigo_hash,redirect_uri,expira_en,code_challenge,sesion_id) VALUES
       (1,10,'c-pkce','https://app.test/cb', now() + interval '5 minutes', oauth.pkce_s256(repeat('a',43)), '00000000-0000-0000-0000-000000000010'),
       (1,10,'c-cerrada','https://app.test/cb', now() + interval '5 minutes', oauth.pkce_s256(repeat('a',43)), '00000000-0000-0000-0000-000000000011'),
       (1,10,'c-vencida','https://app.test/cb', now() + interval '5 minutes', oauth.pkce_s256(repeat('a',43)), '00000000-0000-0000-0000-000000000012')$q$);
SELECT prueba.comprobar('canje: un verificador que no corresponde al challenge', $q$SELECT resultado = 'pkce_invalido' AND usuario IS NULL FROM oauth.codigo_canjear(1,'c-pkce','https://app.test/cb',repeat('b',43))$q$);
SELECT prueba.comprobar('canje: sin verificador', $q$SELECT resultado = 'pkce_invalido' FROM oauth.codigo_canjear(1,'c-pkce','https://app.test/cb',NULL)$q$);
SELECT prueba.comprobar('canje: un verificador mal formado', $q$SELECT resultado = 'pkce_invalido' FROM oauth.codigo_canjear(1,'c-pkce','https://app.test/cb','corto')$q$);
SELECT prueba.comprobar('canje: con el verificador correcto entrega usuario, organización y sesión (los intentos fallidos no gastaron el código)',
  $q$SELECT resultado = 'ok' AND usuario = 10 AND organizacion = 1 AND sesion = '00000000-0000-0000-0000-000000000010'::uuid FROM oauth.codigo_canjear(1,'c-pkce','https://app.test/cb',repeat('a',43))$q$);
SELECT prueba.probar('cerrar la sesión de un código pendiente y vencer la de otro', 'acepta',
  $q$UPDATE oauth.sesion SET revocada_en = now() WHERE sesion_id = '00000000-0000-0000-0000-000000000011';
     UPDATE oauth.sesion SET expira_en = now() - interval '1 minute' WHERE sesion_id = '00000000-0000-0000-0000-000000000012'$q$);
SELECT prueba.comprobar('canje: con la sesión cerrada no se entrega nada', $q$SELECT resultado = 'sesion_inactiva' AND usuario IS NULL FROM oauth.codigo_canjear(1,'c-cerrada','https://app.test/cb',repeat('a',43))$q$);
SELECT prueba.comprobar('canje: con la sesión vencida tampoco', $q$SELECT resultado = 'sesion_inactiva' FROM oauth.codigo_canjear(1,'c-vencida','https://app.test/cb',repeat('a',43))$q$);

SELECT prueba.probar('una sesión que dura 60 días', 'rechaza',
  $q$INSERT INTO oauth.sesion(persona_id,expira_en) VALUES (10, now() + interval '60 days')$q$, 'ck_sesion_vida');
SELECT prueba.comprobar('sesión: la abierta se encuentra y devuelve la persona', $q$SELECT persona_id = 10 AND mfa_verificado_en IS NULL FROM app.sesion_buscar('00000000-0000-0000-0000-000000000010')$q$);
SELECT prueba.comprobar('sesión: la cerrada no se encuentra', $q$SELECT count(*) = 0 FROM app.sesion_buscar('00000000-0000-0000-0000-000000000011')$q$);
SELECT prueba.comprobar('sesión: la vencida no se encuentra', $q$SELECT count(*) = 0 FROM app.sesion_buscar('00000000-0000-0000-0000-000000000012')$q$);
SELECT prueba.comprobar('sesión: una desconocida no se encuentra', $q$SELECT count(*) = 0 FROM app.sesion_buscar(gen_random_uuid())$q$);
SELECT prueba.probar('refresh tokens ligados a la sesión 10 (uno ya cerrada: la 11)', 'acepta',
  $q$INSERT INTO oauth.refresh_token(cliente_id,usuario_id,sesion_id,valor_hash,expira_en) VALUES
     (1,10,'00000000-0000-0000-0000-000000000010','r-sso-1', now() + interval '1 day'), (1,10,'00000000-0000-0000-0000-000000000010','r-sso-2', now() + interval '1 day')$q$);
SELECT prueba.comprobar('rotar: el refresh de una sesión abierta rota', $q$SELECT resultado = 'ok' AND token_nuevo IS NOT NULL FROM oauth.rotar_refresh(1,'r-sso-1','r-sso-1b', now() + interval '1 day')$q$);
SELECT prueba.comprobar('rotar: el refresh nuevo hereda la sesión', $q$SELECT sesion_id = '00000000-0000-0000-0000-000000000010'::uuid FROM oauth.refresh_token WHERE valor_hash = 'r-sso-1b'$q$);
SELECT prueba.probar('cerrar la sesión 10', 'acepta', $q$UPDATE oauth.sesion SET revocada_en = now() WHERE sesion_id = '00000000-0000-0000-0000-000000000010'$q$);
SELECT prueba.comprobar('cerrar una sesión revoca todos sus refresh tokens',
  $q$SELECT count(*) = 3 AND bool_and(revocado) FROM oauth.refresh_token WHERE sesion_id = '00000000-0000-0000-0000-000000000010'$q$);
SELECT prueba.probar('un refresh que nació de la sesión ya cerrada pero sin revocar', 'acepta',
  $q$INSERT INTO oauth.refresh_token(cliente_id,usuario_id,sesion_id,valor_hash,expira_en) VALUES (1,10,'00000000-0000-0000-0000-000000000010','r-sso-3', now() + interval '1 day')$q$);
SELECT prueba.comprobar('rotar: con la sesión cerrada no rota', $q$SELECT resultado = 'sesion_inactiva' AND token_nuevo IS NULL FROM oauth.rotar_refresh(1,'r-sso-3','x', now() + interval '1 day')$q$);
SELECT prueba.probar('una sesión de la persona 30 y cambiar su contraseña', 'acepta',
  $q$INSERT INTO oauth.sesion(sesion_id,persona_id,expira_en) VALUES ('00000000-0000-0000-0000-000000000030', 30, now() + interval '12 hours');
     SELECT app.clave_cambiar(30, '$2b$10$nueva3')$q$);
SELECT prueba.comprobar('cambiar la contraseña cierra las sesiones de inicio de sesión', $q$SELECT revocada_en IS NOT NULL FROM oauth.sesion WHERE sesion_id = '00000000-0000-0000-0000-000000000030'$q$);
SELECT prueba.probar('una sesión de una persona que no existe', 'rechaza',
  $q$INSERT INTO oauth.sesion(persona_id,expira_en) VALUES (999, now() + interval '1 hour')$q$, 'sesion_persona_id_fkey');
SELECT prueba.probar('un evento de bitácora con una sesión que no existe', 'rechaza',
  $q$INSERT INTO central.usuario_evento(usuario_id,tipo,sesion_id) VALUES (10,'login',gen_random_uuid())$q$, 'usuario_evento_sesion_id_fkey');
SELECT prueba.probar('horas de sesión fuera de límites', 'rechaza',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('sesion_horas','800','int')$q$, 'ck_parametro_limites');
SELECT prueba.probar('0 horas de sesión', 'rechaza',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('sesion_horas','0','int')$q$, 'ck_parametro_limites');
SELECT prueba.probar('12 horas de sesión', 'acepta',
  $q$INSERT INTO central.parametro_config(clave,valor,tipo_valor) VALUES ('sesion_horas','12','int')$q$);

SELECT prueba.probar('un cliente público (app móvil) sin secreto', 'acepta',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,confidencial,redirect_uris) VALUES (2,'desarrollo','app-movil-pub',NULL,'Móvil',false,ARRAY['https://movil.test/cb'])$q$);
SELECT prueba.comprobar('cliente público: la búsqueda lo marca no confidencial y sin secreto',
  $q$SELECT NOT confidencial AND client_secret_hash IS NULL FROM app.cliente_oauth_buscar('app-movil-pub')$q$);
SELECT prueba.comprobar('cliente confidencial: sigue con su secreto', $q$SELECT confidencial AND client_secret_hash IS NOT NULL FROM app.cliente_oauth_buscar('app-test')$q$);
SELECT prueba.probar('un cliente confidencial sin secreto', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre) VALUES (1,'desarrollo','conf-sin-secreto',NULL,'X')$q$, 'ck_cliente_confidencial');
SELECT prueba.probar('un cliente público con secreto', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,confidencial) VALUES (1,'desarrollo','pub-con-secreto','h','X',false)$q$, 'ck_cliente_confidencial');
SELECT prueba.probar('una cuenta de servicio pública', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre,tipo,grant_types,confidencial) VALUES (1,'desarrollo','svc-publico',NULL,'X','servicio','{client_credentials}',false)$q$, 'ck_cliente_publico');

SELECT prueba.comprobar('claves de firma: al principio no hay ninguna', $q$SELECT (SELECT count(*) FROM app.clave_firma_publicas()) = 0 AND (SELECT count(*) FROM app.clave_firma_activa()) = 0$q$);
SELECT prueba.comprobar('claves de firma: la primera', $q$SELECT app.clave_firma_rotar('kid-1', 'ES256', 'publica-1', 'privada-cifrada-1') IS NOT NULL$q$);
SELECT prueba.comprobar('claves de firma: es la activa y se publica', $q$SELECT (SELECT kid FROM app.clave_firma_activa()) = 'kid-1' AND (SELECT count(*) FROM app.clave_firma_publicas()) = 1$q$);
SELECT prueba.comprobar('claves de firma: rotar deja una nueva', $q$SELECT app.clave_firma_rotar('kid-2', 'ES256', 'publica-2', 'privada-cifrada-2') IS NOT NULL$q$);
SELECT prueba.comprobar('claves de firma: ahora firma la nueva', $q$SELECT (SELECT kid FROM app.clave_firma_activa()) = 'kid-2'$q$);
SELECT prueba.comprobar('claves de firma: la anterior queda retirada pero se sigue publicando, la nueva primero',
  $q$SELECT array_agg(kid || ':' || estado) = ARRAY['kid-2:activa', 'kid-1:retirada'] FROM app.clave_firma_publicas()$q$);
SELECT prueba.comprobar('claves de firma: la retirada anota cuándo', $q$SELECT retirada_en IS NOT NULL FROM oauth.clave_firma WHERE kid = 'kid-1'$q$);
SELECT prueba.probar('una segunda clave activa', 'rechaza',
  $q$INSERT INTO oauth.clave_firma(kid,clave_publica,clave_privada_cifrada) VALUES ('kid-3','p','c')$q$, 'uq_clave_firma_activa');
SELECT prueba.probar('rotar con un identificador repetido', 'rechaza', $q$SELECT app.clave_firma_rotar('kid-2', 'ES256', 'p', 'c')$q$, 'uq_clave_firma_kid');
SELECT prueba.comprobar('claves de firma: el rotar fallido no dejó a medias (la activa sigue siendo kid-2)',
  $q$SELECT (SELECT kid FROM app.clave_firma_activa()) = 'kid-2' AND (SELECT count(*) FROM oauth.clave_firma WHERE estado = 'activa') = 1$q$);
SELECT prueba.probar('un algoritmo no permitido (HS256)', 'rechaza',
  $q$SELECT app.clave_firma_rotar('kid-4', 'HS256', 'p', 'c')$q$, 'ck_clave_firma_algoritmo');
SELECT prueba.probar('una clave retirada sin fecha de retiro', 'rechaza',
  $q$INSERT INTO oauth.clave_firma(kid,clave_publica,clave_privada_cifrada,estado) VALUES ('kid-5','p','c','retirada')$q$, 'ck_clave_firma_retirada');
SELECT prueba.probar('revocar la clave retirada', 'acepta', $q$UPDATE oauth.clave_firma SET estado = 'revocada' WHERE kid = 'kid-1'$q$);
SELECT prueba.comprobar('claves de firma: la revocada ya no se publica', $q$SELECT count(*) = 1 AND bool_and(kid = 'kid-2') FROM app.clave_firma_publicas()$q$);
SELECT prueba.comprobar('auditoría: la clave privada no queda en el registro',
  $q$SELECT count(*) >= 2 AND bool_and(NOT (datos_despues ? 'clave_privada_cifrada')) FROM central.audit_log WHERE entidad = 'oauth.clave_firma'$q$);

DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'serlogin_app') THEN CREATE ROLE serlogin_app NOLOGIN; END IF; END $$;
SELECT prueba.comprobar('la base solo admite conexiones de central_api (PUBLIC no puede conectarse)',
  $q$SELECT NOT has_database_privilege('public', current_database(), 'CONNECT') AND has_database_privilege('central_api', current_database(), 'CONNECT')$q$);
SELECT prueba.comprobar('el rol de otras aplicaciones (serlogin_app) no puede leer central.usuario',
  $q$SELECT NOT has_table_privilege('serlogin_app', 'central.usuario', 'SELECT')$q$);
SELECT prueba.comprobar('central_api no puede borrar personas, usuarios, organizaciones ni aplicaciones (baja lógica)',
  $q$SELECT NOT has_table_privilege('central_api', 'central.persona', 'DELETE') AND NOT has_table_privilege('central_api', 'central.usuario', 'DELETE')
        AND NOT has_table_privilege('central_api', 'central.organizacion', 'DELETE') AND NOT has_table_privilege('central_api', 'central.aplicacion', 'DELETE')$q$);
SELECT prueba.comprobar('solo central_api puede rotar refresh tokens y canjear códigos',
  $q$SELECT has_function_privilege('central_api', 'oauth.rotar_refresh(bigint,text,text,timestamptz)', 'EXECUTE') AND NOT has_function_privilege('serlogin_app', 'oauth.rotar_refresh(bigint,text,text,timestamptz)', 'EXECUTE')
        AND has_function_privilege('central_api', 'oauth.codigo_canjear(bigint,text,text,text)', 'EXECUTE') AND NOT has_function_privilege('serlogin_app', 'oauth.codigo_canjear(bigint,text,text,text)', 'EXECUTE')$q$);
SELECT prueba.comprobar('la consulta de la aplicación entrega sus redirect_uri registradas',
  $q$SELECT redirect_uris = ARRAY['https://app.test/cb'] FROM app.cliente_oauth_buscar('app-test')$q$);
SELECT prueba.comprobar('el rol de otras aplicaciones (serlogin_app) no puede ejecutar el login ni la réplica',
  $q$SELECT NOT has_function_privilege('serlogin_app', 'app.login_buscar(citext)', 'EXECUTE') AND NOT has_function_privilege('serlogin_app', 'app.replica_usuario(bigint)', 'EXECUTE')$q$);

-- ── RLS ──
SELECT prueba.comprobar('RLS: todas las tablas la tienen activada y forzada',
  $q$SELECT count(*) = 0 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE c.relkind = 'r' AND n.nspname IN ('central','oauth') AND NOT (c.relrowsecurity AND c.relforcerowsecurity)$q$);
SELECT prueba.comprobar('RLS: ninguna tabla quedó sin política, salvo las selladas (que la API ni siquiera puede tocar)',
  $q$SELECT count(*) = 0 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE c.relkind = 'r' AND n.nspname IN ('central','oauth')
       AND NOT EXISTS (SELECT 1 FROM pg_policies p WHERE p.schemaname = n.nspname AND p.tablename = c.relname)
       AND has_table_privilege('central_api', c.oid, 'SELECT, INSERT, UPDATE, DELETE')$q$);
SELECT prueba.comprobar('RLS: las tablas selladas son exactamente las claves de firma, el historial de contraseñas y los enlaces de un solo uso',
  $q$SELECT array_agg(c.relname ORDER BY c.relname) = ARRAY['clave_firma','credencial_historial','token_accion']::name[] FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE c.relkind = 'r' AND n.nspname IN ('central','oauth')
       AND NOT EXISTS (SELECT 1 FROM pg_policies p WHERE p.schemaname = n.nspname AND p.tablename = c.relname)$q$);

SET LOCAL ROLE central_api;
SELECT set_config('app.org_id', '', true), set_config('app.usuario_id', '', true);
SELECT prueba.comprobar('RLS: sin organización no se ve ningún usuario', $q$SELECT count(*) = 0 FROM central.usuario$q$);
SELECT prueba.comprobar('RLS: los módulos se leen sin organización', $q$SELECT count(*) > 0 FROM central.modulo$q$);
SELECT prueba.comprobar('login: encuentra al usuario activo', $q$SELECT count(*) = 1 FROM app.login_buscar('jefe@a.ec')$q$);
SELECT prueba.comprobar('login: NO devuelve al bloqueado', $q$SELECT count(*) = 0 FROM app.login_buscar('bloq@a.ec')$q$);
SELECT prueba.comprobar('login: una persona con cuentas en dos organizaciones recibe las dos filas (la API pregunta a cuál entra)', $q$SELECT count(*) = 2 AND array_agg(org_id ORDER BY org_id) = ARRAY[1,2]::bigint[] FROM app.login_buscar('multi@x.ec')$q$);
SELECT prueba.comprobar('login: devuelve la organización para el token', $q$SELECT org_id = 1 FROM app.login_buscar('jefe@a.ec') LIMIT 1$q$);

-- tokens y aplicaciones: la base entrega los datos y el backend decide si sirven
SELECT prueba.comprobar('refresh: devuelve el token vigente', $q$SELECT count(*) = 1 AND bool_and(NOT revocado AND expira_en > now() AND org_id = 1) FROM app.refresh_buscar(1,'vigente')$q$);
SELECT prueba.comprobar('refresh: devuelve el vencido con su fecha', $q$SELECT count(*) = 1 AND bool_and(expira_en < now()) FROM app.refresh_buscar(1,'vencido')$q$);
SELECT prueba.comprobar('refresh: devuelve el revocado marcado como tal', $q$SELECT count(*) = 1 AND bool_and(revocado) FROM app.refresh_buscar(1,'revocado')$q$);
SELECT prueba.comprobar('refresh: una huella desconocida no devuelve nada', $q$SELECT count(*) = 0 FROM app.refresh_buscar(1,'otra')$q$);
SELECT prueba.comprobar('aplicación OAuth: se encuentra por client_id con su estado', $q$SELECT count(*) = 1 AND bool_and(estado = 'activo') FROM app.cliente_oauth_buscar('app-test')$q$);
SELECT prueba.comprobar('aplicación OAuth: un client_id inexistente no devuelve nada', $q$SELECT count(*) = 0 FROM app.cliente_oauth_buscar('no-existe')$q$);

SELECT set_config('app.org_id', '1', true), set_config('app.usuario_id', '10', true);
SELECT prueba.comprobar('RLS: A ve solo sus usuarios', $q$SELECT count(*) > 0 AND bool_and(org_id = 1) FROM central.usuario$q$);
SELECT prueba.comprobar('RLS: A no ve las credenciales de B', $q$SELECT count(*) = 0 FROM central.credencial WHERE persona_id = 20$q$);
SELECT prueba.comprobar('RLS: ni siquiera ve las credenciales de sus propios usuarios (solo la propia persona)', $q$SELECT count(*) = 0 FROM central.credencial WHERE persona_id = 13$q$);
SELECT prueba.comprobar('RLS: la propia persona sí ve su credencial', $q$SELECT count(*) = 1 FROM central.credencial WHERE persona_id = 10$q$);
SELECT prueba.comprobar('RLS: A ve a las personas que tienen cuenta en su organización y no a las de B', $q$SELECT count(*) > 0 AND bool_and(persona_id <> 20) FROM central.persona$q$);
SELECT prueba.probar('RLS: A no crea personas (se usa persona_asegurar)', 'rechaza',
  $q$INSERT INTO central.persona(tipo_documento,documento,nombres,email) VALUES ('cedula','1300000060','X','x60@a.ec')$q$, 'row-level security');
SELECT prueba.probar('RLS: A no cambia el correo de una persona que no es él', 'acepta',
  $q$UPDATE central.persona SET nombres = 'X' WHERE persona_id = 13$q$);
SELECT prueba.comprobar('RLS: ese cambio no se aplicó a nadie', $q$SELECT nombres = 'Bloqueado' FROM central.persona WHERE persona_id = 13$q$);
SELECT prueba.comprobar('RLS: la propia persona sí cambia su nombre', $q$WITH u AS (UPDATE central.persona SET nombres = 'Jefe A' WHERE persona_id = 10 RETURNING 1) SELECT count(*) = 1 FROM u$q$);
SELECT prueba.comprobar('auditoría: el cambio de la propia persona se anota en la organización de quien lo hizo',
  $q$SELECT count(*) = 1 FROM central.audit_log WHERE entidad = 'central.persona' AND accion = 'update' AND entidad_id = 10 AND org_id = 1$q$);
SELECT prueba.probar('RLS: la API no escribe filas en la auditoría', 'rechaza',
  $q$INSERT INTO central.audit_log(org_id,entidad,accion) VALUES (1,'central.rol','delete')$q$, 'permission denied');
SELECT prueba.probar('RLS: A no puede crear un usuario en B', 'rechaza',
  $q$INSERT INTO central.usuario(persona_id,org_id) VALUES (1,2)$q$, 'row-level security');
SELECT prueba.comprobar('RLS: A no puede convertirse en plataforma',
  $q$WITH u AS (UPDATE central.organizacion SET tipo = 'serlogin' WHERE org_id = 1 RETURNING 1) SELECT (SELECT count(*) FROM u) = 0$q$);
SELECT prueba.comprobar('RLS: A ve los roles globales', $q$SELECT count(*) > 0 FROM central.rol WHERE org_id IS NULL$q$);
SELECT prueba.probar('RLS: A no puede asignar a su usuario el rol de la organización B', 'rechaza',
  $q$INSERT INTO central.usuario_rol(usuario_id,rol_id) VALUES (13,51)$q$, 'row-level security');
SELECT prueba.probar('separación de funciones: asignarse un rol a sí mismo', 'rechaza',
  $q$INSERT INTO central.usuario_rol(usuario_id,rol_id) VALUES (10,52)$q$, 'Separación de funciones');
SELECT prueba.probar('separación de funciones: quitarse un rol a sí mismo', 'rechaza',
  $q$UPDATE central.usuario_rol SET vigente_hasta = now() WHERE usuario_id = 10 AND rol_id = 50$q$, 'Separación de funciones');
SELECT prueba.probar('separación de funciones: cambiar los permisos de un rol que él tiene', 'rechaza',
  $q$INSERT INTO central.rol_permiso(rol_id,permiso_id,app_id) VALUES (50,2,1)$q$, 'Separación de funciones');
SELECT prueba.probar('separación de funciones: asignar el rol a OTRA persona sí se puede', 'acepta',
  $q$INSERT INTO central.usuario_rol(usuario_id,rol_id) VALUES (13,52)$q$);
SELECT prueba.probar('separación de funciones: cambiar los permisos de un rol que no tiene sí se puede', 'acepta',
  $q$INSERT INTO central.rol_permiso(rol_id,permiso_id,app_id) VALUES (52,1,1)$q$);
SELECT prueba.probar('la API no borra asignaciones de roles', 'rechaza',
  $q$DELETE FROM central.usuario_rol WHERE usuario_id = 13 AND rol_id = 52$q$, 'permission denied');
SELECT prueba.probar('la API no borra los permisos de un rol', 'rechaza',
  $q$DELETE FROM central.rol_permiso WHERE rol_id = 52$q$, 'permission denied');
SELECT prueba.probar('la API no borra roles ni permisos', 'rechaza',
  $q$DELETE FROM central.rol WHERE rol_id = 52$q$, 'permission denied');
SELECT prueba.comprobar('la asignación hecha en el contexto de un usuario guarda quién la otorgó',
  $q$SELECT otorgado_por = 10 AND vigente_hasta IS NULL FROM central.usuario_rol WHERE usuario_id = 13 AND rol_id = 52$q$);
SELECT prueba.probar('separación de funciones: mover una asignación a sí mismo con UPDATE de usuario_id', 'rechaza',
  $q$UPDATE central.usuario_rol SET usuario_id = 10 WHERE usuario_id = 13 AND rol_id = 52$q$, 'permission denied');
SELECT prueba.probar('separación de funciones: cambiar el rol de una asignación', 'rechaza',
  $q$UPDATE central.usuario_rol SET rol_id = 50 WHERE usuario_id = 13 AND rol_id = 52$q$, 'permission denied');
SELECT prueba.probar('separación de funciones: sacar un permiso de su propio rol moviéndolo con UPDATE de rol_id', 'rechaza',
  $q$UPDATE central.rol_permiso SET rol_id = 52 WHERE rol_id = 50$q$, 'permission denied');
SELECT prueba.probar('historial: falsear quién otorgó una asignación', 'rechaza',
  $q$UPDATE central.usuario_rol SET otorgado_por = 13 WHERE usuario_id = 13 AND rol_id = 52$q$, 'permission denied');
SELECT prueba.probar('historial: falsear desde cuándo vale una asignación', 'rechaza',
  $q$UPDATE central.usuario_rol SET vigente_desde = '2020-01-01' WHERE usuario_id = 13 AND rol_id = 52$q$, 'permission denied');
SELECT prueba.probar('historial: falsear quién otorgó un permiso de rol', 'rechaza',
  $q$UPDATE central.rol_permiso SET otorgado_por = 13 WHERE rol_id = 52$q$, 'permission denied');
SELECT prueba.probar('cerrar la asignación de otro usuario sí se puede', 'acepta',
  $q$UPDATE central.usuario_rol SET vigente_hasta = now() WHERE usuario_id = 13 AND rol_id = 52$q$);
SELECT prueba.probar('cerrar un permiso de un rol que no tiene sí se puede', 'acepta',
  $q$UPDATE central.rol_permiso SET vigente_hasta = now() WHERE rol_id = 52$q$);
SELECT prueba.comprobar('la API solo puede modificar vigente_hasta en las asignaciones',
  $q$SELECT NOT has_column_privilege('central_api', 'central.usuario_rol', 'usuario_id', 'UPDATE')
        AND NOT has_column_privilege('central_api', 'central.usuario_rol', 'otorgado_por', 'UPDATE')
        AND has_column_privilege('central_api', 'central.usuario_rol', 'vigente_hasta', 'UPDATE')
        AND NOT has_column_privilege('central_api', 'central.rol_permiso', 'permiso_id', 'UPDATE')
        AND has_column_privilege('central_api', 'central.rol_permiso', 'vigente_hasta', 'UPDATE')$q$);
SELECT prueba.comprobar('revisión de accesos: roles y último ingreso del usuario',
  $q$SELECT roles @> ARRAY['Jefe A'] AND dias_sin_ingresar = 0 FROM central.v_revision_accesos WHERE usuario_id = 10$q$);
SELECT prueba.comprobar('revisión de accesos: quien nunca ingresó aparece sin fecha',
  $q$SELECT ultimo_ingreso IS NULL AND dias_sin_ingresar IS NULL FROM central.v_revision_accesos WHERE usuario_id = 13$q$);
SELECT prueba.comprobar('revisión de accesos: A no ve a los usuarios de B', $q$SELECT count(*) = 0 FROM central.v_revision_accesos WHERE usuario_id = 20$q$);
SELECT prueba.probar('RLS: una organización cliente no toca el mapeo de migración', 'rechaza',
  $q$INSERT INTO central.mapeo_usuario_legado(sistema,legado_id) VALUES ('x','1')$q$, 'row-level security');
SELECT prueba.comprobar('permisos: el usuario activo tiene los de su rol', $q$SELECT count(*) = 1 FROM central.v_permiso_usuario WHERE usuario_id = 10 AND permiso = 'inventario:leer'$q$);
SELECT prueba.comprobar('permisos: la vista dice de qué aplicación es cada permiso', $q$SELECT count(*) = 1 AND bool_and(app_id = 1) FROM central.v_permiso_usuario WHERE usuario_id = 10$q$);
SELECT prueba.comprobar('permisos: el usuario bloqueado no tiene ninguno', $q$SELECT count(*) = 0 FROM central.v_permiso_usuario WHERE usuario_id = 13$q$);
SELECT prueba.comprobar('permisos: A no ve los permisos de los usuarios de B', $q$SELECT count(*) = 0 FROM central.v_permiso_usuario WHERE usuario_id = 20$q$);
SELECT prueba.probar('RLS: A no puede crear un rol global', 'rechaza', $q$INSERT INTO central.rol(app_id,nombre) VALUES (1,'superadmin')$q$, 'row-level security');
SELECT prueba.probar('RLS: la app no puede borrar la auditoría', 'rechaza', $q$DELETE FROM central.audit_log$q$, 'permission denied');
SELECT prueba.probar('RLS: A no administra credenciales OAuth', 'rechaza',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre) VALUES (1,'desarrollo','app-a','h','App A')$q$, 'row-level security');
SELECT prueba.comprobar('RLS: A no ve el catálogo de aplicaciones (guarda contactos internos)', $q$SELECT count(*) = 0 FROM central.aplicacion$q$);
SELECT prueba.probar('RLS: A no registra aplicaciones', 'rechaza',
  $q$INSERT INTO central.aplicacion(codigo,nombre,tipo,area_responsable,contacto_tecnico) VALUES ('de-a','De A','web','TICS','a@a.ec')$q$, 'row-level security');
SELECT prueba.comprobar('RLS: A sí lee los catálogos (tipos, criticidad, estados, entornos)',
  $q$SELECT (SELECT count(*) FROM central.cat_tipo_aplicacion) = 5 AND (SELECT count(*) FROM central.cat_criticidad) = 3
        AND (SELECT count(*) FROM central.cat_estado_aplicacion) = 4 AND (SELECT count(*) FROM central.cat_entorno) = 3$q$);
SELECT prueba.probar('RLS: A no cambia los catálogos', 'rechaza',
  $q$INSERT INTO central.cat_criticidad(codigo,nombre,orden) VALUES ('critica','Crítica',0)$q$, 'row-level security');
SELECT prueba.comprobar('RLS: A no ve las versiones de las aplicaciones', $q$SELECT count(*) = 0 FROM central.aplicacion_version$q$);
SELECT prueba.probar('RLS: A no registra versiones', 'rechaza',
  $q$INSERT INTO central.aplicacion_version(app_id,mayor,menor,parche) VALUES (1,9,0,0)$q$, 'row-level security');
SELECT prueba.comprobar('RLS: A sí lee las versiones del catálogo de permisos y los estados de versión',
  $q$SELECT (SELECT count(*) FROM central.catalogo_version) = 2 AND (SELECT count(*) FROM central.cat_estado_version) = 3$q$);
SELECT prueba.comprobar('RLS: A no ve la tabla de aplicaciones pero sí puede preguntar qué hacer con una versión',
  $q$SELECT (SELECT count(*) FROM central.aplicacion) = 0 AND app.version_evaluar(1,2,0,0) = 'ok'$q$);
SELECT prueba.probar('la API no borra versiones', 'rechaza', $q$DELETE FROM central.catalogo_version$q$, 'permission denied');
SELECT prueba.probar('la API no borra versiones de aplicaciones', 'rechaza', $q$DELETE FROM central.aplicacion_version$q$, 'permission denied');
SELECT prueba.probar('bitácora: la API no inserta eventos directo', 'rechaza',
  $q$INSERT INTO central.usuario_evento(usuario_id,tipo) VALUES (10,'login')$q$, 'permission denied');
SELECT prueba.comprobar('bitácora: A registra un evento de un usuario de su organización', $q$SELECT app.evento_registrar('logout', 10, 1) IS NOT NULL$q$);
SELECT prueba.comprobar('bitácora: A no puede registrar un evento de un usuario de otra organización', $q$SELECT app.evento_registrar('login', 20, 1) IS NULL$q$);
SELECT prueba.comprobar('bitácora: A lee el catálogo de tipos de evento', $q$SELECT count(*) = 11 FROM central.cat_tipo_evento$q$);
SELECT prueba.probar('RLS: la API no lee el historial de contraseñas', 'rechaza', $q$SELECT * FROM central.credencial_historial$q$, 'permission denied');
SELECT prueba.probar('RLS: la API no lee los enlaces de un solo uso', 'rechaza', $q$SELECT * FROM central.token_accion$q$, 'permission denied');
SELECT prueba.probar('RLS: la API no modifica la credencial directo (solo con las funciones)', 'rechaza',
  $q$UPDATE central.credencial SET hash_password = 'otra' WHERE persona_id = 10$q$, 'permission denied');
SELECT prueba.probar('RLS: ni siquiera quita el bloqueo a mano', 'rechaza',
  $q$UPDATE central.credencial SET intentos_fallidos = 0, bloqueada_hasta = NULL WHERE persona_id = 10$q$, 'permission denied');
SELECT prueba.comprobar('RLS: la API sí puede usar las funciones de enlaces', $q$SELECT app.token_accion_canjear('recuperacion', 'no-existe') IS NULL$q$);
SELECT prueba.comprobar('RLS: A lee el catálogo de tipos de enlace', $q$SELECT count(*) = 3 FROM central.cat_tipo_token_accion$q$);
SELECT prueba.probar('RLS: la persona registra su propio segundo factor', 'acepta',
  $q$INSERT INTO central.factor_mfa(persona_id,secreto_cifrado,confirmado_en) VALUES (10,'cifrado-propio', now())$q$);
SELECT prueba.comprobar('RLS: ve su propio factor y no el de otra persona', $q$SELECT count(*) = 1 AND bool_and(persona_id = 10) FROM central.factor_mfa$q$);
SELECT prueba.probar('RLS: no registra un factor a nombre de otra persona', 'rechaza',
  $q$INSERT INTO central.factor_mfa(persona_id,secreto_cifrado) VALUES (13,'ajeno')$q$, 'row-level security');
SELECT prueba.comprobar('RLS: no ve los códigos de respaldo de otra persona', $q$SELECT count(*) = 0 FROM central.mfa_codigo_recuperacion$q$);
SELECT prueba.probar('RLS: guarda sus propios códigos de respaldo', 'acepta',
  $q$INSERT INTO central.mfa_codigo_recuperacion(persona_id,codigo_hash) VALUES (10,'mio-1')$q$);
SELECT prueba.comprobar('RLS: acepta un código de TOTP una sola vez (el paso 500 sirve, repetirlo no)',
  $q$WITH u AS (UPDATE central.factor_mfa SET ultimo_paso = 500 WHERE persona_id = 10 AND activo AND (ultimo_paso IS NULL OR ultimo_paso < 500) RETURNING 1) SELECT count(*) = 1 FROM u$q$);
SELECT prueba.comprobar('RLS: el mismo paso repetido ya no se acepta (replay)',
  $q$WITH u AS (UPDATE central.factor_mfa SET ultimo_paso = 500 WHERE persona_id = 10 AND activo AND (ultimo_paso IS NULL OR ultimo_paso < 500) RETURNING 1) SELECT count(*) = 0 FROM u$q$);
SELECT prueba.comprobar('RLS: el administrador de la organización ve quién tiene segundo factor sin ver secretos ajenos',
  $q$SELECT app.mfa_activa(10) AND NOT app.mfa_activa(13)$q$);
SELECT prueba.probar('RLS: la persona abre su propia sesión de inicio de sesión', 'acepta',
  $q$INSERT INTO oauth.sesion(sesion_id,persona_id,expira_en) VALUES ('00000000-0000-0000-0000-0000000000a1', 10, now() + interval '12 hours')$q$);
SELECT prueba.probar('RLS: no abre una sesión a nombre de otra persona', 'rechaza',
  $q$INSERT INTO oauth.sesion(persona_id,expira_en) VALUES (13, now() + interval '12 hours')$q$, 'row-level security');
SELECT prueba.comprobar('RLS: solo ve sus propias sesiones', $q$SELECT count(*) >= 1 AND bool_and(persona_id = 10) FROM oauth.sesion$q$);
SELECT prueba.comprobar('RLS: no puede cerrar la sesión de otra persona',
  $q$WITH u AS (UPDATE oauth.sesion SET revocada_en = now() WHERE persona_id = 30 RETURNING 1) SELECT count(*) = 0 FROM u$q$);
SELECT prueba.comprobar('RLS: sí cierra la suya',
  $q$WITH u AS (UPDATE oauth.sesion SET revocada_en = now() WHERE sesion_id = '00000000-0000-0000-0000-0000000000a1' RETURNING 1) SELECT count(*) = 1 FROM u$q$);
SELECT prueba.probar('RLS: la API no lee las claves de firma directo', 'rechaza', $q$SELECT * FROM oauth.clave_firma$q$, 'permission denied');
SELECT prueba.comprobar('RLS: la API sí publica las claves públicas por la función', $q$SELECT count(*) = 1 AND bool_and(kid = 'kid-2') FROM app.clave_firma_publicas()$q$);
SELECT prueba.comprobar('RLS: la API pide la clave activa para firmar', $q$SELECT kid = 'kid-2' AND clave_privada_cifrada = 'privada-cifrada-2' FROM app.clave_firma_activa()$q$);
SELECT prueba.comprobar('RLS: la API busca una sesión por su identificador aunque no la vea', $q$SELECT count(*) = 0 FROM app.sesion_buscar('00000000-0000-0000-0000-000000000011')$q$);
SELECT prueba.probar('RLS: A no cambia el catálogo de tipos de evento', 'rechaza',
  $q$INSERT INTO central.cat_tipo_evento(codigo,nombre,orden) VALUES ('nuevo','Nuevo',99)$q$, 'row-level security');

SELECT set_config('app.org_id', '3', true);
SELECT prueba.comprobar('RLS: SERLOGIN ve los usuarios de todas las organizaciones', $q$SELECT count(DISTINCT org_id) = 3 FROM central.usuario$q$);
SELECT prueba.probar('RLS: SERLOGIN sí administra aplicaciones OAuth', 'acepta',
  $q$INSERT INTO oauth.credencial_cliente(app_id,entorno,client_id,client_secret_hash,nombre) VALUES (1,'desarrollo','app-movil','h','App móvil')$q$);
SELECT prueba.comprobar('RLS: SERLOGIN ve el catálogo de aplicaciones', $q$SELECT count(*) >= 3 FROM central.aplicacion$q$);
SELECT prueba.comprobar('catálogo: lista las aplicaciones con sus entornos activos y la de criticidad alta primero',
  $q$SELECT (array_agg(codigo ORDER BY ordinality))[1] = 'app-test'
        AND (SELECT entornos_activos FROM central.v_catalogo_aplicaciones WHERE codigo = 'app-test') = ARRAY['desarrollo','pruebas','produccion']
        AND (SELECT modulos FROM central.v_catalogo_aplicaciones WHERE codigo = 'app-test') = 2
     FROM (SELECT codigo, row_number() OVER () AS ordinality FROM central.v_catalogo_aplicaciones) t$q$);
SELECT prueba.comprobar('catálogo: una aplicación dada de baja no muestra entornos activos',
  $q$SELECT entornos_activos IS NULL FROM central.v_catalogo_aplicaciones WHERE codigo = 'app-baja'$q$);
SELECT prueba.comprobar('auditoría: el alta de una aplicación queda registrada',
  $q$SELECT count(*) >= 1 FROM central.audit_log WHERE entidad = 'central.aplicacion' AND accion = 'insert'$q$);
SELECT prueba.comprobar('auditoría: la baja de una aplicación guarda el antes y el después',
  $q$SELECT count(*) = 1 FROM central.audit_log WHERE entidad = 'central.aplicacion' AND accion = 'update'
        AND datos_antes ->> 'estado' = 'desarrollo' AND datos_despues ->> 'estado' = 'baja'$q$);
SELECT prueba.comprobar('OAuth: la búsqueda del cliente dice de qué aplicación y entorno es',
  $q$SELECT app_id = 1 AND entorno = 'produccion' AND estado = 'activo' FROM app.cliente_oauth_buscar('app-test')$q$);
RESET ROLE;

-- organización suspendida (al final: crea otra organización y no debe alterar los conteos de arriba)
SELECT prueba.probar('una organización con un usuario con rol, permiso y sesión', 'acepta',
  $q$INSERT INTO central.organizacion(org_id,slug,nombre,ruc,tipo) VALUES (60,'coop-s','Coop S','666','cliente');
     INSERT INTO central.persona(persona_id,tipo_documento,documento,nombres,email) VALUES (60,'cedula','1300000060','Susp','susp@s.ec');
     INSERT INTO central.usuario(usuario_id,persona_id,org_id) VALUES (60,60,60);
     INSERT INTO central.rol(rol_id,org_id,app_id,nombre) VALUES (600,60,1,'R');
     INSERT INTO central.rol_permiso(rol_id,permiso_id,app_id) VALUES (600,1,1);
     INSERT INTO central.usuario_rol(usuario_id,rol_id) VALUES (60,600);
     INSERT INTO oauth.refresh_token(cliente_id,usuario_id,valor_hash,expira_en) VALUES (1,60,'r-susp', now() + interval '1 day');
     INSERT INTO oauth.sesion(sesion_id,persona_id,expira_en) VALUES ('00000000-0000-0000-0000-000000000060', 60, now() + interval '12 hours')$q$);
SELECT prueba.comprobar('organización activa: el usuario tiene su permiso', $q$SELECT count(*) = 1 FROM central.v_permiso_usuario WHERE usuario_id = 60$q$);
SELECT prueba.probar('suspender la organización', 'acepta', $q$UPDATE central.organizacion SET estado = 'suspendida' WHERE org_id = 60$q$);
SELECT prueba.comprobar('organización suspendida: sus usuarios no tienen permisos efectivos', $q$SELECT count(*) = 0 FROM central.v_permiso_usuario WHERE usuario_id = 60$q$);
SELECT prueba.comprobar('organización suspendida: su refresh no rota', $q$SELECT resultado = 'organizacion_inactiva' FROM oauth.rotar_refresh(1,'r-susp','x', now() + interval '1 day')$q$);
SELECT prueba.probar('un código de autorización de la organización suspendida', 'acepta',
  $q$INSERT INTO oauth.codigo_autorizacion(cliente_id,usuario_id,codigo_hash,redirect_uri,expira_en,code_challenge,sesion_id) VALUES (1,60,'c-susp','https://app.test/cb', now() + interval '5 minutes', oauth.pkce_s256(repeat('a',43)), '00000000-0000-0000-0000-000000000060')$q$);
SELECT prueba.comprobar('organización suspendida: su código de autorización no se canjea', $q$SELECT resultado = 'organizacion_inactiva' FROM oauth.codigo_canjear(1,'c-susp','https://app.test/cb',repeat('a',43))$q$);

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

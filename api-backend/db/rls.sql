-- =====================================================================
-- SERLOGIN ERP — Base de NEGOCIO: Row Level Security
-- Se carga DESPUÉS de ddl_completo.sql. La identidad y el login viven en la base
-- serlogin_central (db/central/); aquí registry es su réplica.
-- =====================================================================
-- Cómo funciona
--   1. El backend se conecta con el rol serlogin_app, que NO es superusuario:
--      un superusuario (postgres) se salta RLS siempre.
--   2. Al empezar cada transacción el backend declara la organización del
--      usuario autenticado (sale del JWT, nunca del request):
--          BEGIN;
--          SELECT set_config('app.org_id', '5', true);   -- true = solo esta transacción
--          ... consultas ...
--          COMMIT;
--      Con un pool de conexiones es obligatorio el modo local (true): si se
--      usara SET de sesión, la conexión llevaría la org de un usuario al siguiente.
--   3. Cada tabla filtra sola. Sin app.org_id declarado no se ve NADA:
--      si el backend lo olvida, falla cerrado, no abierto.
--   4. SERLOGIN (organizacion.tipo = 'serlogin') ve todo. Eso se deduce de la
--      base, no de un parámetro que el backend pueda equivocar.
--
-- Lo que RLS NO cubre y resuelven las FK compuestas (org_id, id):
--   las comprobaciones de FK ignoran RLS, así que una cooperativa que conozca
--   el id de un vehículo ajeno podría referenciarlo desde una fila propia.
-- =====================================================================


-- ── 1. Rol de la aplicación ────────────────────────────────────────────
-- La clave es solo para desarrollo local. En producción:
--   ALTER ROLE serlogin_app PASSWORD '<secreto del gestor de secretos>';
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'serlogin_app') THEN
    CREATE ROLE serlogin_app LOGIN PASSWORD 'serlogin_app_local'
      NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE;
  END IF;
END $$;

GRANT USAGE ON SCHEMA registry, comun, comercial, clientes, inventario, flota, ordenes, incidentes TO serlogin_app;
GRANT SELECT, INSERT, UPDATE, DELETE
  ON ALL TABLES IN SCHEMA registry, comun, comercial, clientes, inventario, flota, ordenes, incidentes TO serlogin_app;
GRANT USAGE, SELECT
  ON ALL SEQUENCES IN SCHEMA registry, comun, comercial, clientes, inventario, flota, ordenes, incidentes TO serlogin_app;

-- Bitácoras de solo inserción también por permisos: ni con un bug el backend puede reescribir la historia.
REVOKE UPDATE, DELETE ON inventario.kardex, comun.audit_log FROM serlogin_app;
-- El stock y el kardex los escribe solo la base al confirmar movimientos: la aplicación no los toca.
REVOKE INSERT, UPDATE, DELETE ON inventario.kardex, inventario.stock FROM serlogin_app;
REVOKE INSERT, UPDATE, DELETE ON comun.secuencia FROM serlogin_app;   -- se numera con comun.siguiente_numero()
-- Los triggers corren como el dueño de la función solo si son SECURITY DEFINER; los de
-- inventario no lo son, así que necesitan que el rol pueda escribir a través de ellos.
ALTER FUNCTION inventario.aplicar_kardex(bigint, bigint, bigint, text, int, numeric, numeric, bigint, text) SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION inventario.aplicar_movimiento(bigint, boolean) SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp;
ALTER FUNCTION inventario.revisar_compra_recibida(bigint) SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp;

-- Tablas que se creen después reciben los mismos permisos (la prueba de integridad
-- además avisa si una tabla nueva quedó sin RLS).
ALTER DEFAULT PRIVILEGES IN SCHEMA registry, comun, comercial, clientes, inventario, flota, ordenes, incidentes
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO serlogin_app;
ALTER DEFAULT PRIVILEGES IN SCHEMA registry, comun, comercial, clientes, inventario, flota, ordenes, incidentes
  GRANT USAGE, SELECT ON SEQUENCES TO serlogin_app;


-- ── 2. Contexto de la petición ─────────────────────────────────────────
CREATE SCHEMA IF NOT EXISTS app;
GRANT USAGE ON SCHEMA app TO serlogin_app;

-- app.org_actual(), app.usuario_actual() y app.es_plataforma() están en ddl_completo.sql:
-- los triggers del DDL las usan. Aquí solo se dan permisos.


-- ── 3. Autenticación ──
-- El login, los refresh tokens y las apps OAuth están en la base serlogin_central
-- (db/central/rls_central.sql). Esta base solo recibe app.org_id / app.usuario_id.
GRANT EXECUTE ON FUNCTION app.org_actual(), app.usuario_actual(), app.es_plataforma(),
                          comun.siguiente_numero(bigint, text) TO serlogin_app;


-- ── 4. Activar RLS en todas las tablas ─────────────────────────────────
-- FORCE para que tampoco el dueño de la tabla se la salte (el superusuario sí, siempre).
DO $$
DECLARE t record;
BEGIN
  FOR t IN SELECT n.nspname, c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
           WHERE c.relkind = 'r' AND n.nspname IN ('registry','comun','comercial','clientes','inventario','flota','ordenes','incidentes')
  LOOP
    EXECUTE format('ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY', t.nspname, t.relname);
    EXECUTE format('ALTER TABLE %I.%I FORCE ROW LEVEL SECURITY', t.nspname, t.relname);
  END LOOP;
END $$;


-- ── 5. Políticas ───────────────────────────────────────────────────────
-- Las funciones van envueltas en (SELECT …) para que PostgreSQL las evalúe una
-- vez por consulta y no una vez por fila.

-- 5.a Tablas operativas con org_id: cada organización lee y escribe lo suyo.
--     WITH CHECK impide crear o mover una fila hacia otra organización.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'comun.configuracion_alerta', 'comun.archivo', 'comun.informe', 'comun.cierre_mes',
    'clientes.cliente', 'clientes.cliente_agencia', 'clientes.contrato', 'clientes.comprobante',
    'inventario.bodega', 'inventario.producto', 'inventario.stock', 'inventario.kardex',
    'inventario.categoria', 'inventario.marca', 'inventario.proveedor', 'inventario.proveedor_producto',
    'inventario.compra', 'inventario.solicitud_compra', 'inventario.movimiento', 'inventario.conteo',
    'ordenes.orden_trabajo',
    'flota.integracion_traccar', 'flota.vehiculo', 'flota.conductor', 'flota.capacitacion',
    'flota.asignacion_vehiculo', 'flota.geocerca', 'flota.alerta_rastreo', 'flota.viaje',
    'flota.llenado_combustible', 'flota.regla_mantenimiento', 'flota.mantenimiento_ejecutado',
    'flota.odometro', 'flota.novedad', 'flota.modelo_lubricante',
    'flota.agencia', 'flota.vehiculo_evento',
    'incidentes.incidente', 'incidentes.siniestro'
  ] LOOP
    EXECUTE format($p$
      CREATE POLICY aislamiento_org ON %s FOR ALL
        USING      (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))
        WITH CHECK (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))
    $p$, t);
  END LOOP;
END $$;

-- 5.a.1 Traslado entre cooperativas (3.3).
--   vehiculo_org y vehiculo_propiedad: la cooperativa lee lo suyo; escribe solo la
--   plataforma (en la práctica, flota.trasladar_vehiculo y el trigger de la moto nueva).
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['flota.vehiculo_org', 'flota.vehiculo_propiedad'] LOOP
    EXECUTE format($p$
      CREATE POLICY lectura_propia ON %s FOR SELECT
        USING (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))
    $p$, t);
    EXECUTE format($p$
      CREATE POLICY escritura_plataforma ON %s FOR ALL
        USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()))
    $p$, t);
  END LOOP;
END $$;
-- El trámite lo ven las dos partes; lo escribe solo la plataforma.
CREATE POLICY lectura_partes ON flota.traslado_vehiculo FOR SELECT
  USING (org_origen_id = (SELECT app.org_actual()) OR org_destino_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));
CREATE POLICY escritura_plataforma ON flota.traslado_vehiculo FOR ALL
  USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));
-- La cooperativa que tuvo la moto sigue viendo su ficha, solo lectura (escribir sigue
-- exigiendo aislamiento_org: ser la dueña actual).
CREATE POLICY lectura_historica ON flota.vehiculo FOR SELECT
  USING (EXISTS (SELECT 1 FROM flota.vehiculo_org vo
                 WHERE vo.vehiculo_id = vehiculo.vehiculo_id AND vo.org_id = (SELECT app.org_actual())));
GRANT EXECUTE ON FUNCTION flota.trasladar_vehiculo(bigint, bigint, date, text) TO serlogin_app;

-- 5.b Las réplicas de central y lo que SERLOGIN le cobra: la cooperativa lo LEE,
--     solo la plataforma lo ESCRIBE. Si una cooperativa pudiera editar su réplica
--     de organizacion, bastaría cambiar tipo a 'serlogin' para verlo todo; si
--     pudiera escribir en pago, podría marcar sus facturas como pagadas.
--     registry.* lo escribe el backend al sincronizar desde central, con contexto de plataforma.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['registry.organizacion', 'registry.usuario', 'comercial.suscripcion', 'comercial.factura_serlogin'] LOOP
    EXECUTE format($p$
      CREATE POLICY lectura_propia ON %s FOR SELECT
        USING (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()))
    $p$, t);
    EXECUTE format($p$
      CREATE POLICY escritura_plataforma ON %s FOR ALL
        USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()))
    $p$, t);
  END LOOP;
END $$;

-- Parámetros del negocio (ciclo de aceite, IVA, avisos): globales, sin org_id.
-- Todos los leen (las vistas y triggers los necesitan); solo la plataforma los cambia.
CREATE POLICY lectura_todos ON comun.parametro FOR SELECT USING (true);
CREATE POLICY escritura_plataforma ON comun.parametro FOR ALL
  USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));

-- Numeración: cada organización ve la suya; solo escribe la base (siguiente_numero es SECURITY DEFINER).
CREATE POLICY lectura_propia ON comun.secuencia FOR SELECT
  USING (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));

CREATE POLICY lectura_propia ON comercial.factura_detalle FOR SELECT
  USING (EXISTS (SELECT 1 FROM comercial.factura_serlogin p WHERE p.factura_id = factura_detalle.factura_id));
CREATE POLICY escritura_plataforma ON comercial.factura_detalle FOR ALL
  USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));

CREATE POLICY lectura_propia ON comercial.pago FOR SELECT
  USING (EXISTS (SELECT 1 FROM comercial.factura_serlogin p WHERE p.factura_id = pago.factura_id));
CREATE POLICY escritura_plataforma ON comercial.pago FOR ALL
  USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()));

-- 5.c Catálogos globales (módulos, permisos, planes, tipos): todos leen, solo la plataforma escribe.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'comercial.plan', 'comercial.plan_modulo',
    'flota.tipo_vehiculo', 'flota.tipo_servicio', 'flota.tipo_documento'
  ] LOOP
    EXECUTE format('CREATE POLICY lectura_todos ON %s FOR SELECT USING (true)', t);
    EXECUTE format($p$
      CREATE POLICY escritura_plataforma ON %s FOR ALL
        USING ((SELECT app.es_plataforma())) WITH CHECK ((SELECT app.es_plataforma()))
    $p$, t);
  END LOOP;
END $$;

-- 5.e Tablas hijas sin org_id: heredan el aislamiento del padre. El EXISTS sobre
--     el padre ya pasa por la política del padre, así que si el padre no es
--     visible, la hija tampoco, y tampoco se le pueden colgar filas nuevas.
--     La columna de la hija va calificada con el nombre de su tabla: sin eso,
--     cuando padre e hija comparten nombre de columna (usuario_id), el EXISTS
--     compararía la columna del padre consigo misma y dejaría pasar todo.
DO $$
DECLARE h record;
BEGIN
  FOR h IN SELECT * FROM (VALUES
    ('comun',      'notificacion',           'usuario_id',   'registry.usuario',           'usuario_id'),
    ('clientes',   'contacto',               'cliente_id',   'clientes.cliente',           'cliente_id'),
    ('clientes',   'comprobante_detalle',    'comprobante_id','clientes.comprobante',      'comprobante_id'),
    ('clientes',   'retencion',              'comprobante_id','clientes.comprobante',      'comprobante_id'),
    ('clientes',   'pago_cliente',           'comprobante_id','clientes.comprobante',      'comprobante_id'),
    ('inventario', 'compra_detalle',         'compra_id',    'inventario.compra',          'compra_id'),
    ('inventario', 'solicitud_compra_linea', 'solicitud_id', 'inventario.solicitud_compra','solicitud_id'),
    ('inventario', 'movimiento_detalle',     'movimiento_id','inventario.movimiento',      'movimiento_id'),
    ('inventario', 'conteo_detalle',         'conteo_id',    'inventario.conteo',          'conteo_id'),
    ('ordenes',    'ot_detalle',             'orden_id',     'ordenes.orden_trabajo',   'orden_id'),
    ('flota',      'vehiculo_documento',     'vehiculo_id',  'flota.vehiculo',             'vehiculo_id'),
    ('flota',      'conductor_documento',    'conductor_id', 'flota.conductor',            'conductor_id'),
    ('flota',      'capacitacion_asistente', 'cap_id',       'flota.capacitacion',         'cap_id'),
    ('incidentes', 'incidente_evento',       'incidente_id', 'incidentes.incidente',       'incidente_id'),
    ('incidentes', 'parte_policial',         'incidente_id', 'incidentes.incidente',       'incidente_id'),
    ('incidentes', 'reporte_ecu911',         'incidente_id', 'incidentes.incidente',       'incidente_id')
  ) AS v(esquema, tabla, columna, padre, columna_padre)
  LOOP
    EXECUTE format(
      'CREATE POLICY por_padre ON %I.%I FOR ALL USING (EXISTS (SELECT 1 FROM %s p WHERE p.%I = %I.%I))',
      h.esquema, h.tabla, h.padre, h.columna_padre, h.tabla, h.columna);
  END LOOP;
END $$;

-- 5.f Bitácoras.
-- audit_log: cada organización ve su auditoría. Se inserta con la org del
-- contexto, o sin org (NULL) solo cuando no hay contexto (procesos del sistema).
CREATE POLICY lectura ON comun.audit_log FOR SELECT
  USING (org_id = (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));
CREATE POLICY insercion ON comun.audit_log FOR INSERT
  WITH CHECK (org_id IS NOT DISTINCT FROM (SELECT app.org_actual()) OR (SELECT app.es_plataforma()));

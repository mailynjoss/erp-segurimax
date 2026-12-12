-- Pruebas de integridad de la base de NEGOCIO (serlogin_erp): cada caso intenta una operación y comprueba
-- que la base haga lo que debe (aceptarla, rechazarla, o no mostrar filas ajenas).
-- Todo corre dentro de una transacción que se deshace al final: no deja datos.
--
--   npm run db:probar
--
-- Termina con error si algún caso falla. Al corregir la estructura, agrega aquí
-- el caso que demuestra la corrección.

\set ON_ERROR_STOP on
\set QUIET on
\pset tuples_only on
\o /dev/null
BEGIN;

-- ── utilidades ─────────────────────────────────────────────────────────
-- Viven en un esquema temporal que desaparece con el ROLLBACK. Los resultados
-- se acumulan en una variable de sesión porque los casos de RLS corren con el
-- rol serlogin_app, que no puede escribir en tablas de prueba.
CREATE SCHEMA prueba;
GRANT USAGE ON SCHEMA prueba TO serlogin_app;

CREATE FUNCTION prueba.anotar(caso text, ok boolean, detalle text) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('prueba.lineas',
    coalesce(current_setting('prueba.lineas', true), '')
      || CASE WHEN ok THEN 'ok' ELSE 'FALLA' END || E'\t' || caso || E'\t' || coalesce(detalle, '') || E'\n',
    false)
$$;

-- probar: ejecuta la sentencia y compara si se aceptó o se rechazó.
-- patron (opcional): el rechazo debe ser por ESA razón, no por otra cualquiera.
CREATE FUNCTION prueba.probar(caso text, esperado text, sentencia text, patron text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE obtenido text := 'acepta'; error text;
BEGIN
  BEGIN
    EXECUTE sentencia;
  EXCEPTION WHEN others THEN
    obtenido := 'rechaza'; error := SQLERRM;
  END;
  PERFORM prueba.anotar(caso,
    obtenido = esperado AND (patron IS NULL OR obtenido = 'acepta' OR error ILIKE '%' || patron || '%'),
    CASE WHEN obtenido <> esperado THEN 'esperaba ' || esperado || coalesce(': ' || error, '')
         WHEN patron IS NOT NULL AND obtenido = 'rechaza' AND error NOT ILIKE '%' || patron || '%'
           THEN 'rechazó por otra razón: ' || error END);
END $$;

-- comprobar: ejecuta una consulta que devuelve true si todo está bien.
CREATE FUNCTION prueba.comprobar(caso text, consulta text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE resultado boolean; error text;
BEGIN
  BEGIN
    EXECUTE consulta INTO resultado;
  EXCEPTION WHEN others THEN
    resultado := false; error := SQLERRM;
  END;
  PERFORM prueba.anotar(caso, coalesce(resultado, false),
    CASE WHEN NOT coalesce(resultado, false) THEN coalesce(error, 'la condición no se cumple') END);
END $$;

-- ── datos mínimos ──────────────────────────────────────────────────────
-- Contexto: se crean los datos como SERLOGIN (org 3) y luego se actúa como la Coop A (usuario 10 = jefe).
SELECT set_config('app.org_id','3',true), set_config('app.usuario_id','10',true);
-- registry es la réplica de la base central; aquí se simula lo que el backend sincroniza
INSERT INTO registry.organizacion(org_id,slug,nombre,tipo,estado) VALUES
  (1,'a','Cooperativa A','cliente','activa'),
  (2,'b','Cooperativa B','cliente','activa'),
  (3,'serlogin','SERLOGIN','serlogin','activa');
INSERT INTO registry.usuario(usuario_id,org_id,nombres,email,estado) VALUES
  (10,1,'Jefe','jefe@a.ec','activo'),
  (11,1,'Juan Técnico','juan@a.ec','activo'),
  (12,1,'Ana Contadora','ana@a.ec','activo');
INSERT INTO inventario.bodega(bodega_id,org_id,codigo,nombre,tipo) VALUES (1,1,'PRI','Bodega principal','principal');
INSERT INTO inventario.bodega(bodega_id,org_id,codigo,nombre,tipo,responsable_id) VALUES (2,1,'MAL-JUAN','Maleta de Juan','maleta',11);
INSERT INTO inventario.producto(producto_id,org_id,codigo,nombre) VALUES (1,1,'FIL','Filtro de aceite'),(2,1,'ACE','Aceite 20W50');
INSERT INTO inventario.proveedor(proveedor_id,org_id,ruc,nombre) VALUES (1,1,'1790000000001','Repuestos SA');
INSERT INTO flota.vehiculo(vehiculo_id,org_id,tipo_vehiculo_id,placa,km_actuales,traccar_device_id) VALUES (1,1,1,'ABC123',10000,'77');
INSERT INTO flota.vehiculo(vehiculo_id,org_id,tipo_vehiculo_id,placa) VALUES (3,2,1,'XYZ009');
INSERT INTO flota.tipo_servicio(tipo_servicio_id,codigo,nombre) VALUES (1,'cambio_aceite','Cambio de aceite');
INSERT INTO flota.regla_mantenimiento(org_id,tipo_servicio_id,intervalo_km) VALUES (1,1,3000);
INSERT INTO flota.conductor(conductor_id,org_id,cedula,nombre,licencia_vencimiento) VALUES (1,1,'1300000099','Pedro Chofer',current_date+365);
SELECT setval('inventario.movimiento_movimiento_id_seq', 100), setval('flota.vehiculo_vehiculo_id_seq', 100),
       setval('comercial.suscripcion_suscripcion_id_seq', 100), setval('ordenes.orden_trabajo_orden_id_seq', 100);
-- de aquí en adelante actuamos como la Cooperativa A (la plataforma puede saltarse reglas de maleta)
SELECT set_config('app.org_id','1',true);
CREATE FUNCTION prueba.stock(b int, p int) RETURNS numeric LANGUAGE sql AS $$
  SELECT coalesce((SELECT cantidad FROM inventario.stock WHERE bodega_id=b AND producto_id=p),0) $$;
GRANT EXECUTE ON FUNCTION prueba.stock(int,int) TO serlogin_app;


-- ══ Estructura ═════════════════════════════════════════════════════════
SELECT prueba.probar('otra placa ABC123 activa en la misma org', 'rechaza',
  $q$INSERT INTO flota.vehiculo(org_id,tipo_vehiculo_id,placa) VALUES (1,1,'ABC123')$q$, 'uq_vehiculo_placa');
SELECT prueba.probar('placa con guion', 'rechaza',
  $q$INSERT INTO flota.vehiculo(org_id,tipo_vehiculo_id,placa) VALUES (1,1,'ABC-124')$q$, 'ck_vehiculo_placa');
SELECT prueba.probar('placa con espacio', 'rechaza',
  $q$INSERT INTO flota.vehiculo(org_id,tipo_vehiculo_id,placa) VALUES (1,1,'ABC 124')$q$, 'ck_vehiculo_placa');
SELECT prueba.probar('placa en minúscula', 'rechaza',
  $q$INSERT INTO flota.vehiculo(org_id,tipo_vehiculo_id,placa) VALUES (1,1,'abc124')$q$, 'ck_vehiculo_placa');
SELECT prueba.probar('código de tipo de vehículo en mayúscula', 'rechaza',
  $q$INSERT INTO flota.tipo_vehiculo(codigo,nombre,categoria) VALUES ('MOTO','Moto repetida','moto')$q$, 'ck_tipo_vehiculo_codigo');
SELECT prueba.probar('código de tipo de vehículo con espacios', 'rechaza',
  $q$INSERT INTO flota.tipo_vehiculo(codigo,nombre,categoria) VALUES (' moto ','Moto repetida','moto')$q$, 'ck_tipo_vehiculo_codigo');
SELECT prueba.probar('mismo device Traccar en otra org', 'acepta',
  $q$UPDATE flota.vehiculo SET traccar_device_id='77' WHERE vehiculo_id=3$q$);
SELECT prueba.probar('evento Traccar 500 en org A', 'acepta',
  $q$INSERT INTO flota.alerta_rastreo(org_id,vehiculo_id,traccar_device_id,traccar_event_id,tipo,ocurrido_en) VALUES (1,1,'77','500','sos',now())$q$);
SELECT prueba.probar('evento 500 en org B (otro servidor)', 'acepta',
  $q$INSERT INTO flota.alerta_rastreo(org_id,vehiculo_id,traccar_device_id,traccar_event_id,tipo,ocurrido_en) VALUES (2,3,'77','500','sos',now())$q$);
SELECT prueba.probar('evento 500 repetido en org A', 'rechaza',
  $q$INSERT INTO flota.alerta_rastreo(org_id,vehiculo_id,traccar_device_id,traccar_event_id,tipo,ocurrido_en) VALUES (1,1,'77','500','sos',now())$q$, 'uq_alerta_traccar_event');
SELECT prueba.probar('alerta de un GPS aún no enlazado se guarda', 'acepta',
  $q$INSERT INTO flota.alerta_rastreo(org_id,traccar_device_id,tipo,ocurrido_en) VALUES (1,'99','sos',now())$q$);
SELECT prueba.comprobar('token Traccar se cifra y se recupera',
  $q$WITH i AS (INSERT INTO flota.integracion_traccar(org_id,base_url,token_cifrado)
                VALUES (1,'https://traccar.local',pgp_sym_encrypt('secreto','clave-del-backend')) RETURNING token_cifrado)
     SELECT pgp_sym_decrypt(token_cifrado,'clave-del-backend') = 'secreto' FROM i$q$);
SELECT prueba.comprobar('IVA por defecto es 15 %',
  $q$SELECT column_default = '15.00' FROM information_schema.columns
     WHERE table_schema='clientes' AND table_name='comprobante_detalle' AND column_name='tarifa_iva'$q$);
SELECT prueba.comprobar('la base está en hora de Ecuador', $q$SELECT current_setting('TimeZone') = 'America/Guayaquil'$q$);


-- ══ Inventario: compra, ingreso, maleta, orden, conteo (v2.3) ═════════
INSERT INTO inventario.compra(compra_id,org_id,proveedor_id,origen,numero_factura,fecha,subtotal,iva,total) VALUES (1,1,1,'manual','N-001',current_date,60,9,69);
INSERT INTO inventario.compra_detalle(detalle_id,compra_id,producto_id,descripcion_proveedor,cantidad,precio_unitario,total_sin_impuesto,valor_iva) VALUES
  (1,1,1,'FILTRO',10,4,40,6),(2,1,2,'ACEITE',4,5,20,3);
SELECT prueba.probar('ingresar más de lo facturado', 'rechaza',
  $q$INSERT INTO inventario.movimiento(movimiento_id,org_id,tipo,numero,bodega_destino_id,compra_id) VALUES (1,1,'ingreso','',1,1);
     INSERT INTO inventario.movimiento_detalle(movimiento_id,producto_id,cantidad,compra_detalle_id) VALUES (1,1,12,1);
     UPDATE inventario.movimiento SET estado='confirmado' WHERE movimiento_id=1$q$, 'por ingresar');
SELECT prueba.probar('ingreso completo de la compra a la principal', 'acepta',
  $q$INSERT INTO inventario.movimiento(movimiento_id,org_id,tipo,numero,bodega_destino_id,compra_id) VALUES (2,1,'ingreso','',1,1);
     INSERT INTO inventario.movimiento_detalle(movimiento_id,producto_id,cantidad,compra_detalle_id) VALUES (2,1,10,1),(2,2,4,2);
     UPDATE inventario.movimiento SET estado='confirmado' WHERE movimiento_id=2$q$);
SELECT prueba.comprobar('la compra quedó recibida y el stock en 10 filtros a costo 4',
  $q$SELECT (SELECT estado FROM inventario.compra WHERE compra_id=1)='recibida' AND prueba.stock(1,1)=10
        AND (SELECT costo_promedio FROM inventario.producto WHERE producto_id=1)=4$q$);
SELECT prueba.probar('editar la factura ya ingresada', 'rechaza', $q$UPDATE inventario.compra SET subtotal=1 WHERE compra_id=1$q$, 'ya tiene ingresos');
SELECT prueba.probar('editar el kardex', 'rechaza', $q$UPDATE inventario.kardex SET cantidad=99$q$, 'libro');
SELECT prueba.probar('escribir el stock a mano', 'rechaza',
  $q$INSERT INTO inventario.stock(org_id,producto_id,bodega_id,cantidad) VALUES (1,1,1,-5)$q$, 'ck_stock_no_negativo');

SELECT prueba.probar('orden que consume de la principal (no de una maleta)', 'rechaza',
  $q$INSERT INTO ordenes.orden_trabajo(org_id,numero,vehiculo_id,tipo_servicio_id,tecnico_id,maleta_id,km_apertura) VALUES (1,'',1,1,11,1,10500)$q$, 'maleta');
SELECT prueba.probar('orden con kilometraje menor al del vehículo', 'rechaza',
  $q$INSERT INTO ordenes.orden_trabajo(org_id,numero,vehiculo_id,tipo_servicio_id,tecnico_id,maleta_id,km_apertura) VALUES (1,'',1,1,11,2,9000)$q$, 'kilometraje');
INSERT INTO ordenes.orden_trabajo(orden_id,org_id,numero,vehiculo_id,tipo_servicio_id,tecnico_id,maleta_id,km_apertura) VALUES (1,1,'',1,1,11,2,10500);
INSERT INTO ordenes.ot_detalle(orden_id,tipo,producto_id,cantidad) VALUES (1,'producto',1,1);
SELECT prueba.comprobar('abrir la orden pone el vehículo en taller y la numera',
  $q$SELECT estado='taller' AND km_actuales=10500 AND (SELECT numero FROM ordenes.orden_trabajo WHERE orden_id=1) LIKE 'OT-%-00001' FROM flota.vehiculo WHERE vehiculo_id=1$q$);
SELECT prueba.probar('segunda orden abierta del mismo vehículo', 'rechaza',
  $q$INSERT INTO ordenes.orden_trabajo(org_id,numero,vehiculo_id,tipo_servicio_id,tecnico_id,maleta_id,km_apertura) VALUES (1,'',1,1,11,2,10500)$q$, 'uq_ot_vehiculo_abierta');
SELECT prueba.probar('cerrar la orden sin haber transferido a la maleta', 'rechaza',
  $q$UPDATE ordenes.orden_trabajo SET estado='cerrada', km_cierre=10500 WHERE orden_id=1$q$, 'Maleta de Juan');

SELECT prueba.probar('transferir 3 filtros y 1 aceite a la maleta', 'acepta',
  $q$INSERT INTO inventario.movimiento(movimiento_id,org_id,tipo,numero,bodega_origen_id,bodega_destino_id) VALUES (3,1,'transferencia','',1,2);
     INSERT INTO inventario.movimiento_detalle(movimiento_id,producto_id,cantidad) VALUES (3,1,3),(3,2,1);
     UPDATE inventario.movimiento SET estado='confirmado' WHERE movimiento_id=3$q$);
SELECT prueba.comprobar('la transferencia salió de la principal y espera que Juan la confirme',
  $q$SELECT estado='por_confirmar' AND prueba.stock(1,1)=7 AND prueba.stock(2,1)=3 FROM inventario.movimiento WHERE movimiento_id=3$q$);
SELECT prueba.probar('el jefe intenta confirmar la maleta por Juan', 'rechaza',
  $q$UPDATE inventario.movimiento SET estado='confirmado' WHERE movimiento_id=3$q$, 'técnico responsable');
SELECT set_config('app.usuario_id','11',true);
SELECT prueba.probar('Juan confirma que recibió la maleta', 'acepta', $q$UPDATE inventario.movimiento SET estado='confirmado' WHERE movimiento_id=3$q$);
SELECT set_config('app.usuario_id','10',true);
SELECT prueba.probar('transferir 50 filtros (solo hay 7)', 'rechaza',
  $q$INSERT INTO inventario.movimiento(movimiento_id,org_id,tipo,numero,bodega_origen_id,bodega_destino_id) VALUES (4,1,'transferencia','',1,2);
     INSERT INTO inventario.movimiento_detalle(movimiento_id,producto_id,cantidad) VALUES (4,1,50);
     UPDATE inventario.movimiento SET estado='confirmado' WHERE movimiento_id=4$q$, 'Stock insuficiente');

SELECT prueba.probar('cerrar la orden pidiendo 5 filtros (la maleta tiene 3)', 'rechaza',
  $q$UPDATE ordenes.ot_detalle SET cantidad=5 WHERE orden_id=1;
     UPDATE ordenes.orden_trabajo SET estado='cerrada', km_cierre=10600 WHERE orden_id=1$q$, 'Maleta de Juan: disponible 3');
INSERT INTO ordenes.ot_detalle(orden_id,tipo,producto_id,cantidad) VALUES (1,'producto',2,1);
INSERT INTO ordenes.ot_detalle(orden_id,tipo,descripcion,cantidad,costo) VALUES (1,'mano_obra','Cambio de aceite',1,5);
SELECT prueba.probar('cerrar la orden con 1 filtro y 1 aceite', 'acepta',
  $q$UPDATE ordenes.orden_trabajo SET estado='cerrada', km_cierre=10600 WHERE orden_id=1$q$);
SELECT prueba.comprobar('el cierre descontó de la maleta al costo real y registró el mantenimiento',
  $q$SELECT prueba.stock(2,1)=2 AND prueba.stock(2,2)=0
        AND (SELECT costo FROM ordenes.ot_detalle WHERE orden_id=1 AND producto_id=1)=4
        AND (SELECT estado||km_actuales FROM flota.vehiculo WHERE vehiculo_id=1)='operativo10600'
        AND (SELECT proximo_km FROM flota.mantenimiento_ejecutado WHERE orden_id=1)=13600$q$);
SELECT prueba.probar('editar una línea de la orden cerrada', 'rechaza',
  $q$UPDATE ordenes.ot_detalle SET cantidad=9 WHERE orden_id=1 AND producto_id=1$q$, 'cerrada');
SELECT prueba.probar('anular la orden cerrada', 'acepta', $q$UPDATE ordenes.orden_trabajo SET estado='anulada' WHERE orden_id=1$q$);
SELECT prueba.comprobar('anular devolvió los repuestos a la maleta', $q$SELECT prueba.stock(2,1)=3 AND prueba.stock(2,2)=1$q$);
SELECT prueba.probar('devolver lo no usado a la principal', 'acepta',
  $q$INSERT INTO inventario.movimiento(movimiento_id,org_id,tipo,numero,bodega_origen_id,bodega_destino_id) VALUES (5,1,'transferencia','',2,1);
     INSERT INTO inventario.movimiento_detalle(movimiento_id,producto_id,cantidad) VALUES (5,1,3);
     UPDATE inventario.movimiento SET estado='confirmado' WHERE movimiento_id=5$q$);

INSERT INTO inventario.conteo(conteo_id,org_id,bodega_id,numero) VALUES (1,1,1,'');
SELECT prueba.comprobar('el conteo cargó el stock del sistema',
  $q$SELECT count(*)=2 AND max(cantidad_sistema) FILTER (WHERE producto_id=1)=10 FROM inventario.conteo_detalle WHERE conteo_id=1$q$);
SELECT prueba.probar('mover stock con la bodega en conteo', 'rechaza',
  $q$INSERT INTO inventario.movimiento(movimiento_id,org_id,tipo,numero,bodega_origen_id) VALUES (6,1,'egreso','',1);
     INSERT INTO inventario.movimiento_detalle(movimiento_id,producto_id,cantidad) VALUES (6,1,1);
     UPDATE inventario.movimiento SET estado='confirmado' WHERE movimiento_id=6$q$, 'conteo físico');
UPDATE inventario.conteo_detalle SET cantidad_contada = CASE WHEN producto_id=1 THEN 9 ELSE cantidad_sistema END WHERE conteo_id=1;
SELECT prueba.probar('cerrar el conteo con una diferencia sin explicar', 'rechaza',
  $q$UPDATE inventario.conteo SET estado='contado' WHERE conteo_id=1$q$, 'sin observación');
UPDATE inventario.conteo_detalle SET observacion='Un filtro dañado' WHERE conteo_id=1 AND producto_id=1;
SELECT prueba.probar('cerrar el conteo con la observación', 'acepta', $q$UPDATE inventario.conteo SET estado='contado' WHERE conteo_id=1$q$);
SELECT prueba.probar('quien contó intenta aprobar', 'rechaza', $q$UPDATE inventario.conteo SET estado='aprobado' WHERE conteo_id=1$q$, 'persona distinta');
SELECT set_config('app.usuario_id','12',true);
SELECT prueba.probar('otra persona aprueba el conteo', 'acepta', $q$UPDATE inventario.conteo SET estado='aprobado' WHERE conteo_id=1$q$);
SELECT set_config('app.usuario_id','10',true);
SELECT prueba.comprobar('la aprobación generó el ajuste y el stock quedó en 9',
  $q$SELECT prueba.stock(1,1)=9 AND (SELECT estado FROM inventario.movimiento WHERE conteo_id=1)='confirmado'$q$);


-- ══ Flota ═════════════════════════════════════════════════════════════
SELECT prueba.probar('tanqueada con kilometraje menor al último', 'rechaza',
  $q$INSERT INTO flota.llenado_combustible(org_id,vehiculo_id,km_actual,galones,costo_total) VALUES (1,1,9000,2,5)$q$, 'kilometraje');
SELECT prueba.probar('tanqueada km 10700', 'acepta',
  $q$INSERT INTO flota.llenado_combustible(org_id,vehiculo_id,km_actual,galones,costo_total) VALUES (1,1,10700,2,5)$q$);
UPDATE flota.conductor SET licencia_vencimiento = current_date - 1 WHERE conductor_id=1;
SELECT prueba.probar('asignar vehículo a conductor con licencia vencida', 'rechaza',
  $q$INSERT INTO flota.asignacion_vehiculo(org_id,vehiculo_id,conductor_id,fecha_inicio) VALUES (1,1,1,current_date)$q$, 'licencia vencida');
UPDATE flota.conductor SET licencia_vencimiento = current_date + 365 WHERE conductor_id=1;
SELECT prueba.probar('asignar con licencia vigente', 'acepta',
  $q$INSERT INTO flota.asignacion_vehiculo(org_id,vehiculo_id,conductor_id,fecha_inicio) VALUES (1,1,1,current_date)$q$);
SELECT prueba.probar('segunda asignación solapada del mismo vehículo', 'rechaza',
  $q$INSERT INTO flota.asignacion_vehiculo(org_id,vehiculo_id,fecha_inicio) VALUES (1,1,current_date+1)$q$, 'ex_asignacion_vehiculo_solape');
SELECT prueba.probar('dar de baja un vehículo con asignación vigente', 'rechaza',
  $q$UPDATE flota.vehiculo SET estado='baja', deleted_at=now() WHERE vehiculo_id=1$q$, 'asignación vigente');
SELECT prueba.probar('dar de baja y reusar la placa', 'acepta',
  $q$UPDATE flota.asignacion_vehiculo SET fecha_fin=current_date WHERE vehiculo_id=1;
     UPDATE flota.vehiculo SET estado='baja', deleted_at=now() WHERE vehiculo_id=1;
     INSERT INTO flota.vehiculo(org_id,tipo_vehiculo_id,placa,traccar_device_id) VALUES (1,1,'ABC123','77')$q$);
SELECT prueba.probar('usar un vehículo dado de baja', 'rechaza',
  $q$INSERT INTO flota.llenado_combustible(org_id,vehiculo_id,km_actual,galones,costo_total) VALUES (1,1,10800,2,5)$q$, 'dado de baja');


-- ══ Facturación, numeración, incidentes, auditoría ════════════════════
INSERT INTO comercial.plan(plan_id,codigo,nombre,precio) VALUES (1,'base','Base',100);
INSERT INTO comercial.suscripcion(suscripcion_id,org_id,plan_id,precio_snapshot,inicio) VALUES (1,1,1,100,'2026-01-01');
SELECT prueba.probar('segunda suscripción vigente solapada', 'rechaza',
  $q$INSERT INTO comercial.suscripcion(org_id,plan_id,precio_snapshot,inicio) VALUES (1,1,100,'2026-06-01')$q$, 'ex_suscripcion_solape');
INSERT INTO comercial.factura_serlogin(factura_id,org_id,suscripcion_id,numero,subtotal,iva) VALUES (1,1,1,'',100,15);
SELECT prueba.comprobar('la factura se numeró sola', $q$SELECT numero='FS-00000001' FROM comercial.factura_serlogin WHERE factura_id=1$q$);
SELECT prueba.probar('pago mayor que la factura', 'rechaza', $q$INSERT INTO comercial.pago(factura_id,monto,metodo) VALUES (1,200,'efectivo')$q$, 'suma pagos');
SELECT prueba.probar('pago parcial y pago final', 'acepta',
  $q$INSERT INTO comercial.pago(factura_id,monto,metodo) VALUES (1,100,'efectivo'),(1,15,'efectivo')$q$);
SELECT prueba.comprobar('la factura quedó pagada con fecha', $q$SELECT estado='pagada' AND fecha_pago IS NOT NULL FROM comercial.factura_serlogin WHERE factura_id=1$q$);

INSERT INTO clientes.cliente(cliente_id,org_id,ruc,razon_social) VALUES (1,1,'1390000000001','COAC Calceta');
INSERT INTO clientes.comprobante(comprobante_id,org_id,cliente_id,tipo,establecimiento,punto_emision,secuencial,subtotal,iva,total) VALUES (1,1,1,'factura','001','001','',100,15,115);
INSERT INTO clientes.comprobante_detalle(comprobante_id,concepto,cantidad,precio_unitario,tarifa_iva) VALUES (1,'Servicio',1,100,15);
SELECT prueba.comprobar('secuencial SRI asignado', $q$SELECT secuencial='000000001' FROM clientes.comprobante WHERE comprobante_id=1$q$);
UPDATE clientes.comprobante SET estado='emitido' WHERE comprobante_id=1;
SELECT prueba.probar('cambiar el total de un comprobante emitido', 'rechaza',
  $q$UPDATE clientes.comprobante SET subtotal=50, total=65 WHERE comprobante_id=1$q$, 'ya fue emitido');
SELECT prueba.probar('cobrar antes de la autorización del SRI', 'rechaza',
  $q$INSERT INTO clientes.pago_cliente(comprobante_id,monto,metodo) VALUES (1,50,'efectivo')$q$, 'autorizada');
UPDATE clientes.comprobante SET estado='autorizado', numero_autorizacion=repeat('1',49) WHERE comprobante_id=1;
SELECT prueba.probar('retención 1 % renta + pago del resto', 'acepta',
  $q$INSERT INTO clientes.retencion(comprobante_id,tipo,porcentaje,base_imponible,valor_retenido,fecha) VALUES (1,'renta',1,100,1,current_date);
     INSERT INTO clientes.pago_cliente(comprobante_id,monto,metodo) VALUES (1,114,'transferencia')$q$);
SELECT prueba.comprobar('el comprobante quedó pagado', $q$SELECT estado='pagado' FROM clientes.comprobante WHERE comprobante_id=1$q$);
SELECT prueba.probar('anular un comprobante cobrado', 'rechaza', $q$UPDATE clientes.comprobante SET estado='anulado' WHERE comprobante_id=1$q$, 'nota de crédito');

SELECT prueba.probar('incidente de A apuntando a un vehículo de B', 'rechaza',
  $q$INSERT INTO incidentes.incidente(org_id,codigo,vehiculo_id,tipo) VALUES (1,'',3,'robo')$q$, 'fk_incidente_vehiculo_id_org');
SELECT prueba.probar('asignar a una moto de A un conductor de B', 'rechaza',
  $q$INSERT INTO flota.conductor(conductor_id,org_id,cedula,nombre,licencia_vencimiento) VALUES (2,2,'1300000088','Chofer B',current_date+365);
     INSERT INTO flota.asignacion_vehiculo(org_id,vehiculo_id,conductor_id,fecha_inicio) VALUES (1,(SELECT max(vehiculo_id) FROM flota.vehiculo WHERE org_id=1),2,current_date+10)$q$, 'fk_asignacion_vehiculo_conductor_id_org');
INSERT INTO incidentes.incidente(incidente_id,org_id,codigo,tipo) VALUES (1,1,'','robo');
SELECT prueba.comprobar('el incidente se codificó solo', $q$SELECT codigo LIKE 'INC-%-0001' FROM incidentes.incidente WHERE incidente_id=1$q$);
SELECT prueba.probar('cerrar incidente sin fecha de cierre', 'rechaza',
  $q$UPDATE incidentes.incidente SET estado='cerrado' WHERE incidente_id=1$q$, 'ck_incidente_cierre');
SELECT prueba.comprobar('la auditoría registra quién cambió qué',
  $q$SELECT count(*) > 0 FROM comun.audit_log WHERE entidad='ordenes.orden_trabajo' AND accion='update' AND usuario_id=10$q$);


-- ══ RLS: aislamiento entre organizaciones ═════════════════════════════
SELECT prueba.comprobar('RLS: todas las tablas la tienen activada y forzada',
  $q$SELECT count(*) = 0 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE c.relkind = 'r' AND n.nspname IN ('registry','comun','comercial','clientes','inventario','flota','ordenes','incidentes')
       AND NOT (c.relrowsecurity AND c.relforcerowsecurity)$q$);
SELECT prueba.comprobar('RLS: ninguna tabla quedó sin política',
  $q$SELECT count(*) = 0 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE c.relkind = 'r' AND n.nspname IN ('registry','comun','comercial','clientes','inventario','flota','ordenes','incidentes')
       AND NOT EXISTS (SELECT 1 FROM pg_policies p WHERE p.schemaname = n.nspname AND p.tablename = c.relname)$q$);
SELECT prueba.comprobar('RLS: la app no es superusuario ni puede saltarse RLS',
  $q$SELECT NOT rolsuper AND NOT rolbypassrls FROM pg_roles WHERE rolname = 'serlogin_app'$q$);
INSERT INTO flota.vehiculo_documento(vehiculo_id,tipo_documento_id) VALUES (3,1);   -- documento de un vehículo de B

-- desde aquí, como el backend
SET LOCAL ROLE serlogin_app;
SELECT set_config('app.org_id', '', true), set_config('app.usuario_id', '', true);
SELECT prueba.comprobar('RLS: sin organización declarada no se ve ningún vehículo', $q$SELECT count(*) = 0 FROM flota.vehiculo$q$);
SELECT prueba.comprobar('RLS: los catálogos se leen sin organización', $q$SELECT count(*) > 0 FROM flota.tipo_vehiculo$q$);

-- como Cooperativa A
SELECT set_config('app.org_id', '1', true), set_config('app.usuario_id', '10', true);
SELECT prueba.comprobar('RLS: A ve solo sus vehículos', $q$SELECT count(*) > 0 AND bool_and(org_id = 1) FROM flota.vehiculo$q$);
SELECT prueba.comprobar('RLS: A no ve las alertas de B', $q$SELECT bool_and(org_id = 1) FROM flota.alerta_rastreo$q$);
SELECT prueba.comprobar('RLS: A no ve los documentos de un vehículo de B', $q$SELECT count(*) = 0 FROM flota.vehiculo_documento$q$);
SELECT prueba.probar('RLS: A no puede crear un vehículo en B', 'rechaza',
  $q$INSERT INTO flota.vehiculo(org_id,tipo_vehiculo_id,placa) VALUES (2,1,'HACK1')$q$, 'row-level security');
SELECT prueba.probar('RLS: A no puede colgar un documento a un vehículo de B', 'rechaza',
  $q$INSERT INTO flota.vehiculo_documento(vehiculo_id,tipo_documento_id) VALUES (3,1)$q$, 'row-level security');
SELECT prueba.comprobar('RLS: A no puede convertirse en plataforma',
  $q$WITH u AS (UPDATE registry.organizacion SET tipo = 'serlogin' WHERE org_id = 1 RETURNING 1) SELECT (SELECT count(*) FROM u) = 0$q$);
SELECT prueba.probar('RLS: A no puede inventarse un usuario en la réplica', 'rechaza',
  $q$INSERT INTO registry.usuario(usuario_id,org_id,nombres,email,estado) VALUES (99,1,'Falso','falso@a.ec','activo')$q$, 'row-level security');
SELECT prueba.comprobar('RLS: A ve la factura que SERLOGIN le emitió', $q$SELECT count(*) = 1 FROM comercial.factura_serlogin$q$);
SELECT prueba.probar('RLS: A no puede registrarse un pago', 'rechaza',
  $q$INSERT INTO comercial.pago(factura_id,monto,metodo) VALUES (1,1,'efectivo')$q$, 'row-level security');
SELECT prueba.probar('RLS: la app no puede borrar la auditoría', 'rechaza', $q$DELETE FROM comun.audit_log$q$, 'permission denied');
SELECT prueba.probar('RLS: la app no puede escribir el kardex ni el stock', 'rechaza',
  $q$UPDATE inventario.stock SET cantidad = 999$q$, 'permission denied');
SELECT prueba.probar('RLS: la app sí mueve stock a través de un movimiento', 'acepta',
  $q$INSERT INTO inventario.movimiento(movimiento_id,org_id,tipo,numero,bodega_origen_id) VALUES (7,1,'egreso','',1);
     INSERT INTO inventario.movimiento_detalle(movimiento_id,producto_id,cantidad) VALUES (7,1,1);
     UPDATE inventario.movimiento SET estado='confirmado' WHERE movimiento_id=7$q$);
SELECT prueba.comprobar('RLS: el egreso descontó y quedó en el kardex', $q$SELECT prueba.stock(1,1)=8 AND (SELECT count(*) FROM inventario.kardex WHERE movimiento_id=7)=1$q$);

-- como SERLOGIN
SELECT set_config('app.org_id', '3', true);
SELECT prueba.comprobar('RLS: SERLOGIN ve los vehículos de todas las organizaciones', $q$SELECT count(DISTINCT org_id) = 2 FROM flota.vehiculo$q$);

RESET ROLE;

-- ── v3.1: tablas y reglas nuevas ───────────────────────────────────────
-- Datos propios de este bloque (se crean como superusuario; RLS no aplica)
INSERT INTO inventario.categoria(categoria_id,org_id,nombre) VALUES (1,1,'Repuestos');
-- vehículo propio para odómetro y aceite (el 1 quedó de baja en las pruebas anteriores)
INSERT INTO flota.vehiculo(vehiculo_id,org_id,tipo_vehiculo_id,placa,modelo,km_actuales) VALUES (20,1,1,'DEF456','XTZ 125',10600);
INSERT INTO flota.mantenimiento_ejecutado(org_id,vehiculo_id,regla_id,km_ejecucion,fecha)
  VALUES (1,20,(SELECT regla_id FROM flota.regla_mantenimiento WHERE org_id=1 AND tipo_servicio_id=1),10600,current_date);

SET ROLE serlogin_app;
SELECT set_config('app.org_id', '1', true), set_config('app.usuario_id', '10', true);

-- comun.parametro: lo sembró el DDL; la app lo lee pero no lo cambia
SELECT prueba.comprobar('parametro: ciclo_km lo lee la app',  $q$SELECT valor = '3000' FROM comun.parametro WHERE clave='ciclo_km'$q$);
SELECT prueba.comprobar('parametro: ciclo_dias lo lee la app', $q$SELECT valor = '90'   FROM comun.parametro WHERE clave='ciclo_dias'$q$);
SELECT prueba.comprobar('parametro: aviso_pct lo lee la app',  $q$SELECT valor = '0.80' FROM comun.parametro WHERE clave='aviso_pct'$q$);
SELECT prueba.comprobar('parametro: la app no puede cambiar el ciclo del aceite',
  $q$WITH u AS (UPDATE comun.parametro SET valor='9999' WHERE clave='ciclo_km' RETURNING 1) SELECT count(*) = 0 FROM u$q$);

-- inventario.categoria
SELECT prueba.comprobar('categoria: excluida_de_conteo es FALSE por defecto',
  $q$SELECT excluida_de_conteo = FALSE FROM inventario.categoria WHERE categoria_id = 1$q$);

-- cierre de mes: bloquea movimiento, orden, compra y odómetro del mes cerrado (RF-21)
SELECT prueba.probar('cierre_mes: la app cierra agosto', 'acepta',
  $q$INSERT INTO comun.cierre_mes(org_id, mes, cerrado_por) VALUES (1, '2026-08-01', 10)$q$);
SELECT prueba.probar('cierre_mes: el mes debe ser día 1', 'rechaza',
  $q$INSERT INTO comun.cierre_mes(org_id, mes, cerrado_por) VALUES (1, '2026-07-15', 10)$q$, 'ck_cierre_mes_primer_dia');
SELECT prueba.probar('cierre_mes: movimiento en el mes cerrado', 'rechaza',
  $q$INSERT INTO inventario.movimiento(org_id,tipo,numero,fecha,bodega_destino_id) VALUES (1,'inventario_inicial','','2026-08-15',1)$q$, 'cerrado');
SELECT prueba.probar('cierre_mes: orden de trabajo en el mes cerrado', 'rechaza',
  $q$INSERT INTO ordenes.orden_trabajo(org_id,numero,vehiculo_id,tipo_servicio_id,tecnico_id,maleta_id,km_apertura,fecha_apertura)
     VALUES (1,'',1,1,11,2,20000,'2026-08-10 09:00-05')$q$, 'cerrado');
SELECT prueba.probar('cierre_mes: compra en el mes cerrado', 'rechaza',
  $q$INSERT INTO inventario.compra(org_id,proveedor_id,origen,numero_factura,fecha) VALUES (1,1,'manual','N-AGO','2026-08-20')$q$, 'cerrado');
SELECT prueba.probar('cierre_mes: odómetro en el mes cerrado', 'rechaza',
  $q$INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (1,20,'2026-08-31',100,'manual')$q$, 'cerrado');
SELECT prueba.probar('cierre_mes: septiembre sigue abierto', 'acepta',
  $q$INSERT INTO inventario.compra(org_id,proveedor_id,origen,numero_factura,fecha) VALUES (1,1,'manual','N-SEP','2026-09-20')$q$);

-- odómetro: lectura coherente sube el km; un retroceso del GPS queda marcado y no lo baja
SELECT prueba.probar('odometro: lectura manual coherente', 'acepta',
  $q$INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (1,20,'2026-10-01',11000,'manual')$q$);
SELECT prueba.comprobar('odometro: subió el km del vehículo a 11000',
  $q$SELECT km_actuales = 11000 FROM flota.vehiculo WHERE vehiculo_id=20$q$);
SELECT prueba.probar('odometro: GPS 12000', 'acepta',
  $q$INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (1,20,'2026-10-02',12000,'gps')$q$);
SELECT prueba.probar('odometro: GPS retrocede a 11500', 'acepta',
  $q$INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (1,20,'2026-10-03',11500,'gps')$q$);
SELECT prueba.comprobar('odometro: el retroceso quedó incoherente y el km sigue en 12000',
  $q$SELECT (SELECT incoherente FROM flota.odometro WHERE vehiculo_id=20 AND fecha='2026-10-03')
        AND (SELECT km_actuales FROM flota.vehiculo WHERE vehiculo_id=20) = 12000$q$);
SELECT prueba.probar('odometro: misma fecha y fuente repetida', 'rechaza',
  $q$INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (1,20,'2026-10-02',12100,'gps')$q$, 'uq_odometro');

-- novedades
SELECT prueba.probar('novedad: abierta con vehículo', 'acepta',
  $q$INSERT INTO flota.novedad(org_id,vehiculo_id,descripcion) VALUES (1,1,'Ruido en la cadena')$q$);
SELECT prueba.probar('novedad: cerrada sin fecha de cierre', 'rechaza',
  $q$INSERT INTO flota.novedad(org_id,vehiculo_id,descripcion,estado) VALUES (1,1,'Prueba','cerrada')$q$, 'ck_novedad_cierre');
SELECT prueba.probar('novedad: sin vehículo (siempre va ligada a una moto)', 'rechaza',
  $q$INSERT INTO flota.novedad(org_id,conductor_id,descripcion) VALUES (1,1,'sin moto')$q$, 'vehiculo_id');
SELECT prueba.probar('novedad: vehículo de otra organización', 'rechaza',
  $q$INSERT INTO flota.novedad(org_id,vehiculo_id,descripcion) VALUES (1,3,'ajeno')$q$, 'fk_novedad_vehiculo_id_org');

-- informes: varios borradores conviven; un número emitido no se repite
SELECT prueba.probar('informe: primer borrador sin número', 'acepta',
  $q$INSERT INTO comun.informe(org_id,tipo,asunto) VALUES (1,'INFORME','Borrador 1')$q$);
SELECT prueba.probar('informe: segundo borrador sin número', 'acepta',
  $q$INSERT INTO comun.informe(org_id,tipo,asunto) VALUES (1,'INFORME','Borrador 2')$q$);
SELECT prueba.probar('informe: número confirmado', 'acepta',
  $q$INSERT INTO comun.informe(org_id,numero,tipo,asunto,estado) VALUES (1,'INFORME N.º 0014-2026-SRLG','INFORME','Emitido','emitido')$q$);
SELECT prueba.probar('informe: mismo número repetido', 'rechaza',
  $q$INSERT INTO comun.informe(org_id,numero,tipo,asunto,estado) VALUES (1,'INFORME N.º 0014-2026-SRLG','INFORME','Duplicado','emitido')$q$, 'uq_informe_numero');

-- aceite por modelo
SELECT prueba.probar('modelo_lubricante: XTZ 125 usa el producto 2', 'acepta',
  $q$INSERT INTO flota.modelo_lubricante(org_id,modelo,producto_id) VALUES (1,'XTZ 125',2)$q$);
SELECT prueba.probar('modelo_lubricante: mismo modelo en minúsculas', 'rechaza',
  $q$INSERT INTO flota.modelo_lubricante(org_id,modelo,producto_id) VALUES (1,'xtz 125',2)$q$, 'uq_modelo_lubricante');

-- estado del aceite
-- el cambio de aceite quedó en km 10600 (orden cerrada arriba); el vehículo va en 12000
SELECT prueba.comprobar('v_estado_aceite: 1400 km recorridos, quedan 1600 y está al día',
  $q$SELECT km_recorridos = 1400 AND km_restantes = 1600 AND estado = 'al_dia' FROM flota.v_estado_aceite WHERE vehiculo_id = 20$q$);
SELECT prueba.comprobar('v_estado_aceite: el vehículo de otra organización no aparece',
  $q$SELECT count(*) = 0 FROM flota.v_estado_aceite WHERE vehiculo_id = 3$q$);

RESET ROLE;

-- ── v3.3: flota — estados, novedad, agencias, eventos y traslado entre cooperativas ──
-- Datos propios de este bloque (como superusuario, contexto de la Coop A)
SELECT set_config('app.org_id','1',true), set_config('app.usuario_id','10',true);
INSERT INTO flota.vehiculo(vehiculo_id,org_id,tipo_vehiculo_id,placa,km_actuales) VALUES (30,1,1,'TRA030',5000);
INSERT INTO flota.vehiculo(vehiculo_id,org_id,tipo_vehiculo_id,placa,km_actuales,traccar_device_id) VALUES (31,1,1,'TRA031',100,'88');
INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (1,30,current_date-10,5200,'manual');
INSERT INTO flota.agencia(agencia_id,org_id,nombre) VALUES (1,1,'Matriz'),(2,2,'Manta');
SELECT setval('flota.agencia_agencia_id_seq', 100);
INSERT INTO flota.asignacion_vehiculo(org_id,vehiculo_id,agencia_id,fecha_inicio) VALUES (1,30,1,current_date-30);

-- estados y novedad
SELECT prueba.probar('estado: la moto pasa a no operativa y vuelve', 'acepta',
  $q$UPDATE flota.vehiculo SET estado='no_operativa' WHERE vehiculo_id=30;
     UPDATE flota.vehiculo SET estado='operativo' WHERE vehiculo_id=30$q$);
SELECT prueba.probar('estado: valor fuera del catálogo', 'rechaza',
  $q$UPDATE flota.vehiculo SET estado='perdida' WHERE vehiculo_id=30$q$, 'ck_vehiculo_estado');
SELECT prueba.probar('novedad: urgencia del catálogo anterior (critica)', 'rechaza',
  $q$INSERT INTO flota.novedad(org_id,vehiculo_id,descripcion,urgencia) VALUES (1,30,'Frenos','critica')$q$, 'ck_novedad_urgencia');
SELECT prueba.probar('novedad: emergencia', 'acepta',
  $q$INSERT INTO flota.novedad(org_id,vehiculo_id,fecha,descripcion,urgencia) VALUES (1,30,current_date-12,'Sin frenos','emergencia')$q$);
SELECT prueba.comprobar('novedad: la urgencia por defecto es rutina',
  $q$SELECT column_default = '''rutina''::text' FROM information_schema.columns
     WHERE table_schema='flota' AND table_name='novedad' AND column_name='urgencia'$q$);

-- placa, propiedad inicial y cooperativa fija
SELECT prueba.probar('placa: la misma placa activa en otra organización', 'rechaza',
  $q$INSERT INTO flota.vehiculo(org_id,tipo_vehiculo_id,placa) VALUES (2,1,'TRA030')$q$, 'uq_vehiculo_placa');
SELECT prueba.comprobar('propiedad: la moto nueva nace con su período abierto desde siempre',
  $q$SELECT desde = '-infinity' AND hasta IS NULL FROM flota.vehiculo_propiedad WHERE vehiculo_id=30 AND org_id=1$q$);
SELECT prueba.probar('propiedad: cambiar la cooperativa a mano', 'rechaza',
  $q$UPDATE flota.vehiculo SET org_id=2 WHERE vehiculo_id=30$q$, 'trasladar_vehiculo');

-- agencias y eventos
SELECT prueba.probar('agencia: asignar una moto de A a una agencia de B', 'rechaza',
  $q$INSERT INTO flota.asignacion_vehiculo(org_id,vehiculo_id,agencia_id,fecha_inicio) VALUES (1,20,2,current_date)$q$, 'fk_asignacion_vehiculo_agencia_id_org');
SELECT prueba.probar('agencia: el mismo nombre dos veces en la cooperativa', 'rechaza',
  $q$INSERT INTO flota.agencia(org_id,nombre) VALUES (1,'Matriz')$q$, 'uq_flota_agencia_nombre');
SELECT prueba.probar('evento: retiro a taller', 'acepta',
  $q$INSERT INTO flota.vehiculo_evento(org_id,vehiculo_id,tipo,fecha,motivo,fuente) VALUES (1,30,'retiro_taller',current_date-8,'Cadena','acta')$q$);
SELECT prueba.probar('evento: tipo fuera del catálogo', 'rechaza',
  $q$INSERT INTO flota.vehiculo_evento(org_id,vehiculo_id,tipo,fecha,motivo,fuente) VALUES (1,30,'robo',current_date,'x','acta')$q$, 'ck_vehiculo_evento_tipo');
SELECT prueba.probar('evento: no se modifica', 'rechaza',
  $q$UPDATE flota.vehiculo_evento SET motivo='otro' WHERE vehiculo_id=30 AND tipo='retiro_taller'$q$, 'no se modifican');

-- traslado: solo SERLOGIN, con motivo, sin órdenes abiertas, sin pisar registros de la cooperativa de origen
SELECT prueba.probar('traslado: una cooperativa no puede trasladar', 'rechaza',
  $q$SELECT flota.trasladar_vehiculo(30, 2, current_date-5, 'Reasignación')$q$, 'Solo SERLOGIN');
SELECT set_config('app.org_id','3',true);
SELECT prueba.probar('traslado: sin motivo', 'rechaza',
  $q$SELECT flota.trasladar_vehiculo(30, 2, current_date-5, ' ')$q$, 'motivo');
SELECT prueba.probar('traslado: fecha futura', 'rechaza',
  $q$SELECT flota.trasladar_vehiculo(30, 2, current_date+1, 'Reasignación')$q$, 'futura');
SELECT prueba.probar('traslado: con una orden abierta', 'rechaza',
  $q$INSERT INTO ordenes.orden_trabajo(org_id,numero,vehiculo_id,tipo_servicio_id,tecnico_id,maleta_id,km_apertura) VALUES (1,'',30,1,11,2,5300);
     SELECT flota.trasladar_vehiculo(30, 2, current_date-5, 'Reasignación')$q$, 'orden de trabajo abierta');
SELECT prueba.probar('traslado: fecha anterior a registros de la cooperativa de origen', 'rechaza',
  $q$SELECT flota.trasladar_vehiculo(30, 2, current_date-15, 'Reasignación')$q$, 'ya tiene registros');
SELECT prueba.probar('traslado: de A a B', 'acepta',
  $q$SELECT flota.trasladar_vehiculo(30, 2, current_date-5, 'Reasignación a la Coop B')$q$);
SELECT prueba.comprobar('traslado: la moto es de B, con el período de A cerrado y el de B abierto',
  $q$SELECT (SELECT org_id FROM flota.vehiculo WHERE vehiculo_id=30) = 2
        AND (SELECT hasta FROM flota.vehiculo_propiedad WHERE vehiculo_id=30 AND org_id=1) = current_date-5
        AND (SELECT desde FROM flota.vehiculo_propiedad WHERE vehiculo_id=30 AND org_id=2 AND hasta IS NULL) = current_date-5$q$);
SELECT prueba.comprobar('traslado: cerró la asignación y registró el trámite y el evento con el km',
  $q$SELECT (SELECT fecha_fin FROM flota.asignacion_vehiculo WHERE vehiculo_id=30) = current_date-6
        AND (SELECT km_al_traslado FROM flota.traslado_vehiculo WHERE vehiculo_id=30) = 5200
        AND (SELECT count(*) FROM flota.vehiculo_evento WHERE vehiculo_id=30 AND tipo='traslado' AND org_id=2) = 1$q$);
SELECT prueba.comprobar('traslado: la historia de A no se reescribe',
  $q$SELECT org_id = 1 FROM flota.odometro WHERE vehiculo_id=30 AND fecha=current_date-10$q$);
SELECT prueba.probar('traslado: A ya no registra hechos nuevos de la moto', 'rechaza',
  $q$INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (1,30,current_date,5300,'manual')$q$, 'no tenía el vehículo');
SELECT prueba.probar('traslado: B no registra hechos antes de recibirla', 'rechaza',
  $q$INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (2,30,current_date-7,5300,'manual')$q$, 'no tenía el vehículo');
SELECT prueba.probar('traslado: B registra la lectura de la moto recibida', 'acepta',
  $q$INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (2,30,current_date-2,5300,'manual')$q$);
SELECT prueba.probar('traslado: la moto vuelve a A', 'acepta',
  $q$SELECT flota.trasladar_vehiculo(30, 1, current_date, 'Regresa a la Coop A')$q$);
SELECT prueba.comprobar('traslado: tres períodos y dos organizaciones, sin duplicar',
  $q$SELECT (SELECT count(*) FROM flota.vehiculo_propiedad WHERE vehiculo_id=30) = 3
        AND (SELECT count(*) FROM flota.vehiculo_org WHERE vehiculo_id=30) = 2$q$);
SELECT prueba.probar('traslado: a otra cooperativa sin el mismo servidor Traccar', 'acepta',
  $q$SELECT flota.trasladar_vehiculo(31, 2, current_date, 'Reasignación')$q$);
SELECT prueba.comprobar('traslado: el GPS se suelta si el servidor Traccar no es el mismo',
  $q$SELECT traccar_device_id IS NULL FROM flota.vehiculo WHERE vehiculo_id=31$q$);

-- quién ve qué después del traslado (como el backend)
SET ROLE serlogin_app;
SELECT set_config('app.org_id', '2', true), set_config('app.usuario_id', '', true);
SELECT prueba.comprobar('RLS traslado: B, que tuvo la moto, ya no ve su ficha (GPS, km, estado)',
  $q$SELECT count(*) = 0 FROM flota.vehiculo WHERE vehiculo_id=30$q$);
SELECT prueba.comprobar('RLS traslado: B ve la ficha mínima de la moto que tuvo',
  $q$SELECT count(*) = 1 AND bool_and(placa = 'TRA030') FROM flota.v_vehiculo_anterior WHERE vehiculo_id=30$q$);
SELECT prueba.comprobar('RLS traslado: la ficha mínima no trae GPS, km ni estado',
  $q$SELECT count(*) = 0 FROM information_schema.columns
     WHERE table_schema='flota' AND table_name='v_vehiculo_anterior' AND column_name IN ('gps_lat','gps_lon','km_actuales','estado','traccar_device_id')$q$);
SELECT prueba.comprobar('RLS traslado: B no puede editar la moto que tuvo',
  $q$WITH u AS (UPDATE flota.vehiculo SET color='ROJO' WHERE vehiculo_id=30 RETURNING 1) SELECT count(*) = 0 FROM u$q$);
SELECT prueba.comprobar('RLS traslado: B ve solo sus propias lecturas de la moto',
  $q$SELECT count(*) = 1 AND bool_and(org_id = 2) FROM flota.odometro WHERE vehiculo_id=30$q$);
SELECT prueba.comprobar('RLS traslado: B no ve el historial técnico de una moto que ya no es suya',
  $q$SELECT count(*) = 0 FROM flota.v_historial_tecnico_vehiculo WHERE vehiculo_id=30$q$);
SELECT prueba.comprobar('RLS traslado: B ve los dos trámites en los que fue parte',
  $q$SELECT count(*) = 2 FROM flota.traslado_vehiculo WHERE vehiculo_id=30$q$);
SELECT prueba.probar('RLS traslado: B no puede trasladar', 'rechaza',
  $q$SELECT flota.trasladar_vehiculo(31, 1, current_date, 'x')$q$, 'Solo SERLOGIN');
SELECT prueba.probar('RLS traslado: B no puede escribir períodos de propiedad', 'rechaza',
  $q$INSERT INTO flota.vehiculo_propiedad(vehiculo_id,org_id,desde) VALUES (31,2,current_date+1)$q$, 'row-level security');
SELECT set_config('app.org_id', '1', true);
SELECT prueba.comprobar('RLS traslado: A, dueña actual, ve el historial técnico con lo que hizo B',
  $q$SELECT count(DISTINCT org_id) = 2 FROM flota.v_historial_tecnico_vehiculo WHERE vehiculo_id=30 AND origen='odometro'$q$);
SELECT prueba.comprobar('RLS traslado: A no ve las lecturas de B en la tabla',
  $q$SELECT bool_and(org_id = 1) FROM flota.odometro WHERE vehiculo_id=30$q$);
RESET ROLE;

-- ── correcciones de la auditoría (migración 013) ───────────────────────
SELECT set_config('app.org_id','1',true), set_config('app.usuario_id','10',true);
INSERT INTO flota.vehiculo(vehiculo_id,org_id,tipo_vehiculo_id,placa,km_actuales) VALUES
  (32,1,1,'TRA032',100),(33,1,1,'TRA033',200),(34,1,1,'TRA034',300);
INSERT INTO flota.viaje(org_id,vehiculo_id,inicio_at) VALUES (1,32,now()-interval '3 days');
INSERT INTO flota.novedad(org_id,vehiculo_id,fecha,descripcion) VALUES (1,33,current_date-3,'Cadena suena');
INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (1,33,current_date-10,200,'manual');
INSERT INTO flota.mantenimiento_ejecutado(org_id,vehiculo_id,regla_id,km_ejecucion,fecha)
  VALUES (1,34,(SELECT regla_id FROM flota.regla_mantenimiento WHERE org_id=1 AND tipo_servicio_id=1),300,current_date-20);

-- H1: un viaje abierto bloquearía a la cooperativa nueva
SELECT set_config('app.org_id','3',true);
SELECT prueba.probar('traslado: con un viaje abierto', 'rechaza',
  $q$SELECT flota.trasladar_vehiculo(32, 2, current_date-1, 'Reasignación')$q$, 'viaje abierto');
SELECT prueba.probar('traslado: con el viaje ya cerrado', 'acepta',
  $q$UPDATE flota.viaje SET fin_at = now() - interval '2 days' WHERE vehiculo_id=32;
     SELECT flota.trasladar_vehiculo(32, 2, current_date-1, 'Reasignación')$q$);
SELECT prueba.probar('traslado: B puede abrir su propio viaje en la moto recibida', 'acepta',
  $q$INSERT INTO flota.viaje(org_id,vehiculo_id,inicio_at) VALUES (2,32,now())$q$);
SELECT prueba.probar('traslado: 33 y 34 pasan a B', 'acepta',
  $q$SELECT flota.trasladar_vehiculo(33, 2, current_date-1, 'Reasignación');
     SELECT flota.trasladar_vehiculo(34, 2, current_date-1, 'Reasignación')$q$);

-- H5: período cerrado — solo SERLOGIN escribe
SELECT set_config('app.org_id','1',true);
SELECT prueba.probar('período cerrado: A registra una lectura retroactiva de la moto 33', 'rechaza',
  $q$INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (1,33,current_date-9,205,'manual')$q$, 'ya está cerrado');
SELECT prueba.probar('período cerrado: A mueve una lectura vieja a hoy', 'rechaza',
  $q$UPDATE flota.odometro SET fecha = current_date WHERE vehiculo_id=33 AND org_id=1$q$, 'no tenía el vehículo');
SELECT set_config('app.org_id','3',true);
SELECT prueba.probar('período cerrado: SERLOGIN sí puede cargar historia', 'acepta',
  $q$INSERT INTO flota.odometro(org_id,vehiculo_id,fecha,km,fuente) VALUES (1,33,current_date-8,210,'manual')$q$);

-- como B, el backend
SET ROLE serlogin_app;
SELECT set_config('app.org_id', '2', true), set_config('app.usuario_id', '', true);
-- H2: la novedad abierta de A viaja con la moto, sin conductor
SELECT prueba.comprobar('H2: B ve la novedad abierta de la moto 33 en el historial técnico',
  $q$SELECT count(*) = 1 AND bool_and(detalle = 'Cadena suena') FROM flota.v_historial_tecnico_vehiculo
     WHERE vehiculo_id=33 AND origen='novedad_abierta'$q$);
SELECT prueba.comprobar('H2: el historial técnico no tiene columna de conductor',
  $q$SELECT count(*) = 0 FROM information_schema.columns
     WHERE table_schema='flota' AND table_name='v_historial_tecnico_vehiculo' AND column_name LIKE '%conductor%'$q$);
-- H3: el aceite que cambió A cuenta para B
SELECT prueba.comprobar('H3: B ve el último cambio de aceite que hizo A (no «sin_registro»)',
  $q$SELECT estado = 'al_dia' AND km_ultimo_cambio = 300 FROM flota.v_estado_aceite WHERE vehiculo_id=34$q$);
-- H4: la anterior no ve la ficha
SELECT set_config('app.org_id', '1', true);
SELECT prueba.comprobar('H4: A no ve la ficha de la moto 33 que ya no es suya',
  $q$SELECT count(*) = 0 FROM flota.vehiculo WHERE vehiculo_id=33$q$);
SELECT prueba.comprobar('H4: A ve la ficha mínima de las motos que trasladó',
  $q$SELECT count(*) = 4 FROM flota.v_vehiculo_anterior WHERE vehiculo_id IN (31,32,33,34)$q$);
SELECT prueba.comprobar('H4: el estado del aceite de la moto 34 ya no aparece para A',
  $q$SELECT count(*) = 0 FROM flota.v_estado_aceite WHERE vehiculo_id=34$q$);
RESET ROLE;

-- ── 014: cooperativa y agencia ─────────────────────────────────────────
-- Una cooperativa es una organización de tipo 'cliente'; solo ellas tienen agencias.
-- (como superusuario: el control no depende del rol de quien escribe)
SELECT prueba.probar('agencia: SERLOGIN no es una cooperativa y no tiene agencias', 'rechaza',
  $q$INSERT INTO flota.agencia(org_id,nombre) VALUES (3,'Oficina')$q$, 'cooperativa cliente');
SELECT prueba.probar('agencia: una organización que no existe', 'rechaza',
  $q$INSERT INTO flota.agencia(org_id,nombre) VALUES (999,'Fantasma')$q$, 'cooperativa cliente');
SELECT prueba.probar('agencia: una cooperativa cliente sí puede', 'acepta',
  $q$INSERT INTO flota.agencia(org_id,nombre) VALUES (2,'Bahía')$q$);
SELECT prueba.probar('agencia: pasar una agencia a SERLOGIN', 'rechaza',
  $q$UPDATE flota.agencia SET org_id=3 WHERE agencia_id=1$q$, 'cooperativa cliente');
SELECT prueba.probar('agencia: renombrar y desactivar', 'acepta',
  $q$UPDATE flota.agencia SET nombre='Matriz Norte', activo=false WHERE agencia_id=1$q$);

-- registry.v_cooperativa: solo las organizaciones 'cliente' (sin SERLOGIN ni Segurimax)
INSERT INTO registry.organizacion(org_id,slug,nombre,tipo,estado) VALUES
  (4,'segurimax','Segurimax','segurimax','activa'),
  (5,'vieja','Coop Vieja','cliente','baja');
SET ROLE serlogin_app;
SELECT set_config('app.org_id','3',true);
SELECT prueba.comprobar('cooperativa: SERLOGIN ve las cooperativas cliente, sin él ni Segurimax',
  $q$SELECT count(*) = 3 AND bool_and(org_id IN (1,2,5)) AND bool_or(estado = 'baja') FROM registry.v_cooperativa$q$);
SELECT set_config('app.org_id','1',true);
SELECT prueba.comprobar('cooperativa: una cooperativa se ve solo a sí misma',
  $q$SELECT count(*) = 1 AND min(org_id) = 1 AND min(nombre) = 'Cooperativa A' FROM registry.v_cooperativa$q$);
RESET ROLE;

-- una cooperativa dada de baja en la réplica no bloquea el trabajo con sus agencias existentes
SELECT prueba.probar('agencia: una agencia de una cooperativa dada de baja se sigue pudiendo editar', 'acepta',
  $q$UPDATE registry.organizacion SET deleted_at = now() WHERE org_id = 2;
     UPDATE flota.agencia SET activo = false WHERE org_id = 2$q$);
SELECT prueba.probar('agencia: no se crean agencias nuevas en una cooperativa dada de baja', 'rechaza',
  $q$INSERT INTO flota.agencia(org_id,nombre) VALUES (2,'Otra')$q$, 'cooperativa cliente');

-- Alta y estados de una cooperativa: nace en central (de ahí viene su org_id) y aquí solo se registra la réplica.
-- La escribe únicamente la plataforma. Activa <-> suspendida; la baja es el estado 'baja' con su fecha (libera el slug).
SET ROLE serlogin_app;
SELECT set_config('app.org_id','3',true);
SELECT prueba.probar('cooperativa: SERLOGIN registra una cooperativa nueva', 'acepta',
  $q$INSERT INTO registry.organizacion(org_id,slug,nombre,tipo,estado) VALUES (6,'nueva','Coop Nueva','cliente','activa')$q$);
SELECT prueba.comprobar('cooperativa: la nueva aparece en la vista',
  $q$SELECT count(*) = 1 FROM registry.v_cooperativa WHERE org_id = 6 AND estado = 'activa'$q$);
SELECT prueba.probar('cooperativa: el slug no se repite entre las activas', 'rechaza',
  $q$INSERT INTO registry.organizacion(org_id,slug,nombre,tipo,estado) VALUES (7,'nueva','Otra','cliente','activa')$q$, 'uq_registry_org_slug');
SELECT prueba.probar('cooperativa: el org_id no se repite', 'rechaza',
  $q$INSERT INTO registry.organizacion(org_id,slug,nombre,tipo,estado) VALUES (6,'otro-slug','Otra','cliente','activa')$q$, 'organizacion_pkey');
SELECT prueba.probar('cooperativa: tipo fuera del catálogo', 'rechaza',
  $q$INSERT INTO registry.organizacion(org_id,slug,nombre,tipo,estado) VALUES (7,'rara','Rara','agencia','activa')$q$, 'ck_registry_org_tipo');
SELECT prueba.probar('cooperativa: suspender y reactivar', 'acepta',
  $q$UPDATE registry.organizacion SET estado = 'suspendida' WHERE org_id = 6;
     UPDATE registry.organizacion SET estado = 'activa' WHERE org_id = 6$q$);
SELECT prueba.probar('cooperativa: dar de baja (estado y fecha)', 'acepta',
  $q$UPDATE registry.organizacion SET estado = 'baja', deleted_at = now() WHERE org_id = 6$q$);
SELECT prueba.comprobar('cooperativa: la dada de baja sale de la vista',
  $q$SELECT count(*) = 0 FROM registry.v_cooperativa WHERE org_id = 6$q$);
SELECT prueba.probar('cooperativa: la baja libera el slug', 'acepta',
  $q$INSERT INTO registry.organizacion(org_id,slug,nombre,tipo,estado) VALUES (7,'nueva','Coop Nueva 2','cliente','activa')$q$);
SELECT set_config('app.org_id','1',true);
SELECT prueba.probar('cooperativa: una cooperativa no puede registrar otra', 'rechaza',
  $q$INSERT INTO registry.organizacion(org_id,slug,nombre,tipo,estado) VALUES (8,'hack','Hack','cliente','activa')$q$, 'row-level security');
SELECT prueba.comprobar('cooperativa: una cooperativa no puede suspender a otra',
  $q$WITH u AS (UPDATE registry.organizacion SET estado = 'suspendida' WHERE org_id = 7 RETURNING 1) SELECT (SELECT count(*) FROM u) = 0$q$);
RESET ROLE;

-- ── 015: traslado y bitácora ───────────────────────────────────────────
-- La moto nace como stock de SERLOGIN (org 3) y se traslada a la cooperativa. Como SERLOGIN, sin RLS.
SELECT set_config('app.org_id','3',true), set_config('app.usuario_id','10',true);
INSERT INTO flota.vehiculo(vehiculo_id,org_id,tipo_vehiculo_id,placa,km_actuales) VALUES
  (40,3,1,'STK040',0), (41,1,1,'BAJ041',10), (42,1,1,'BAJ042',10), (43,1,1,'DEV043',10);

-- B1: el evento 'traslado' lleva su traslado_id y ningún otro tipo lo lleva
SELECT prueba.probar('evento: un traslado sin su traslado_id', 'rechaza',
  $q$INSERT INTO flota.vehiculo_evento(org_id,vehiculo_id,tipo,fecha,motivo,fuente) VALUES (3,40,'traslado',current_date,'x','acta')$q$, 'ck_vehiculo_evento_traslado');
SELECT prueba.probar('evento: un traslado_id en otro tipo de evento', 'rechaza',
  $q$INSERT INTO flota.vehiculo_evento(org_id,vehiculo_id,tipo,fecha,motivo,fuente,traslado_id)
     VALUES (3,40,'retiro_taller',current_date,'x','acta',(SELECT min(traslado_id) FROM flota.traslado_vehiculo))$q$, 'ck_vehiculo_evento_traslado');

-- B2: el destino es una cooperativa cliente o SERLOGIN
SELECT prueba.probar('traslado: a Segurimax (no es cooperativa ni SERLOGIN)', 'rechaza',
  $q$SELECT flota.trasladar_vehiculo(40, 4, current_date, 'Prueba')$q$, 'ni SERLOGIN');
SELECT prueba.probar('traslado: del stock de SERLOGIN a una cooperativa', 'acepta',
  $q$SELECT flota.trasladar_vehiculo(40, 1, current_date, 'Entrega a la cooperativa')$q$);
SELECT prueba.comprobar('traslado: la moto 40 es de la cooperativa y el período de SERLOGIN quedó cerrado',
  $q$SELECT (SELECT org_id FROM flota.vehiculo WHERE vehiculo_id = 40) = 1
        AND (SELECT hasta FROM flota.vehiculo_propiedad WHERE vehiculo_id = 40 AND org_id = 3) = current_date
        AND (SELECT count(*) FROM flota.vehiculo_evento WHERE vehiculo_id = 40 AND tipo = 'traslado' AND org_id = 1) = 1$q$);
SELECT prueba.probar('traslado: devolver una moto de la cooperativa al stock de SERLOGIN', 'acepta',
  $q$SELECT flota.trasladar_vehiculo(43, 3, current_date, 'Devolución al stock')$q$);
SELECT prueba.comprobar('traslado: la moto 43 volvió a SERLOGIN',
  $q$SELECT org_id = 3 FROM flota.vehiculo WHERE vehiculo_id = 43$q$);

-- B3: la baja deja su evento
SELECT set_config('app.org_id','1',true);
SELECT set_config('flota.motivo_baja','Vendida a un particular',true);
SELECT prueba.probar('baja: la moto 41 con motivo declarado', 'acepta',
  $q$UPDATE flota.vehiculo SET estado = 'baja', deleted_at = now() WHERE vehiculo_id = 41$q$);
SELECT prueba.comprobar('baja: queda el evento con el motivo, la fuente y quien la dio',
  $q$SELECT count(*) = 1 AND bool_and(motivo = 'Vendida a un particular' AND fuente = 'sistema' AND org_id = 1 AND created_by = 10)
     FROM flota.vehiculo_evento WHERE vehiculo_id = 41 AND tipo = 'baja'$q$);
SELECT set_config('flota.motivo_baja','',true);
SELECT prueba.probar('baja: la moto 42 sin motivo', 'acepta',
  $q$UPDATE flota.vehiculo SET estado = 'baja', deleted_at = now() WHERE vehiculo_id = 42$q$);
SELECT prueba.comprobar('baja: sin motivo declarado queda el motivo por defecto',
  $q$SELECT count(*) = 1 AND bool_and(motivo = 'Baja del vehículo') FROM flota.vehiculo_evento WHERE vehiculo_id = 42 AND tipo = 'baja'$q$);

-- ── resultado ──────────────────────────────────────────────────────────
\o
SELECT CASE split_part(l, E'\t', 1) WHEN 'ok' THEN '  ok     ' ELSE '  FALLA  ' END
       || split_part(l, E'\t', 2)
       || CASE WHEN split_part(l, E'\t', 3) <> '' THEN '  (' || split_part(l, E'\t', 3) || ')' ELSE '' END
FROM unnest(string_to_array(rtrim(current_setting('prueba.lineas'), E'\n'), E'\n')) AS l;

SELECT count(*) FILTER (WHERE l LIKE 'ok' || E'\t' || '%') || ' de ' || count(*) || ' casos correctos'
FROM unnest(string_to_array(rtrim(current_setting('prueba.lineas'), E'\n'), E'\n')) AS l;

DO $$ BEGIN
  IF current_setting('prueba.lineas') LIKE '%FALLA' || E'\t' || '%' THEN
    RAISE EXCEPTION 'hay casos de integridad que fallan';
  END IF;
END $$;

ROLLBACK;

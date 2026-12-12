/* Anotaciones del plano de SERLOGIN.
   El catálogo de PostgreSQL da la estructura (tipos, NOT NULL, únicos, FK);
   esto da el porqué. Lo que no está aquí sale de la base tal cual.

   note : qué guarda la tabla y qué decisión la explica. Una o dos frases.
   cols : solo las columnas cuya razón de ser no se deduce del nombre. */

module.exports = {

/* ── REGISTRY ─────────────────────────────────────────────────────── */

'registry.organizacion': {
  note: 'Réplica de central.organizacion, que vive en la base compartida serlogin_central. Está aquí para que el resto pueda apuntarle con claves foráneas (entre bases no hay FK) y para que RLS sepa quién es la plataforma. La escribe el backend al sincronizar, no la aplicación. Una cooperativa nueva nace en central (de ahí su org_id) y aquí solo se registra la réplica, siempre con la plataforma: activa ↔ suspendida, y la baja es estado baja con deleted_at (libera el slug).',
  cols: {
    org_id: 'El mismo id que en la base central. No se genera aquí.',
    tipo: "serlogin = la plataforma, ve todo. cliente = cada cooperativa (Calceta, Chone, 15 de Abril…): la vista registry.v_cooperativa las lista, sin SERLOGIN ni Segurimax.",
    sincronizado_en: 'Cuándo se copió por última vez desde central.',
  }},
'registry.usuario': {
  note: 'Réplica mínima de central.usuario: lo justo para auditar quién hizo qué, asignar técnicos y responsables de maleta. La contraseña y los roles se quedan en la base central.',
  cols: { usuario_id: 'El mismo id que en la base central.' }},

/* ── COMUN ────────────────────────────────────────────────────────── */

'comun.audit_log': {
  note: 'Auditoría del negocio: compras, órdenes, movimientos, vehículos, facturas. La escriben triggers con el antes y el después en JSONB, con la organización y el usuario del contexto. La auditoría de identidad (usuarios, roles) está en la base central.',
  cols: {
    entidad: 'Esquema y tabla afectada, en texto. Sin FK: debe poder auditar incluso lo que ya se borró.',
    datos_antes: 'Fila completa antes del cambio, sin secretos. JSONB para no atarse a las columnas de cada tabla.',
  }},

/* ── COMERCIAL ────────────────────────────────────────────────────── */

'comercial.plan': {
  note: 'Los planes comerciales que SERLOGIN vende. El precio de aquí es el vigente; el que se cobró queda congelado en suscripcion.' },
'comercial.plan_modulo': {
  note: 'Qué módulos incluye cada plan. Guarda el código del módulo porque el catálogo de módulos vive en la base central; lo valida el backend.' },
'comercial.suscripcion': {
  note: 'Una cooperativa contratando un plan. No se pisa al renovar: se cierra con fin y se abre otra. Una restricción de exclusión impide dos vigentes que se crucen.',
  cols: { precio_snapshot: 'Precio congelado al contratar. Si mañana sube el plan, esta suscripción sigue cobrando lo pactado.' }},
'comercial.factura_serlogin': {
  note: 'Lo que SERLOGIN le cobra a la cooperativa por el servicio. Distinta de clientes.comprobante, que es lo que la cooperativa factura a los suyos.',
  cols: {
    org_id: 'Denormalizado a propósito: se podría llegar por suscripcion_id, pero listar facturas por cliente es la consulta más repetida.',
    total: 'Columna generada (subtotal + iva). El motor la calcula; nadie la puede desajustar desde el backend.',
  }},
'comercial.factura_detalle': {
  note: 'Líneas de la factura.',
  cols: { subtotal: 'Generada (cantidad × precio_unitario).' }},
'comercial.pago': {
  note: 'Abonos contra una factura. Existe porque el estado y la fecha en la factura no soportaban pagos parciales ni reembolsos.',
  cols: { referencia_pasarela: 'Para conciliar con el banco o la pasarela. Vacío en pagos en efectivo.' }},
'comun.notificacion': {
  note: 'Cola de envíos. Se inserta aquí y un worker despacha; el estado dice en qué punto va.',
  cols: {
    dedup_key: 'Evita el mismo aviso dos veces. Índice único parcial, porque en PostgreSQL NULL nunca choca con NULL.',
    intentos: 'Contador de reintentos, con tope de 10 en la base: una notificación fallida no se reintenta para siempre.',
  }},
'comun.configuracion_alerta': {
  note: 'Quién quiere enterarse de qué y por qué canal.',
  cols: { usuario_id: 'NULL = la alerta va a toda la organización. Con valor = solo a esa persona.' }},
'comun.secuencia': {
  note: 'Numeración de documentos por organización: órdenes, movimientos, incidentes, facturas y secuenciales del SRI. comun.siguiente_numero() la incrementa dentro de la misma transacción, así dos usuarios nunca reciben el mismo número y no quedan saltos si algo falla.',
  cols: { clave: "Un contador por tipo de documento: 'orden_trabajo:2026', 'movimiento:transferencia', 'sri:factura:001-001'." }},
'comun.parametro': {
  note: 'Parámetros del negocio que la Gerencia puede ajustar sin tocar código: ciclo de cambio de aceite, aviso preventivo, IVA y milímetros mínimos de llanta. Son globales (sin org_id): todos los leen, solo la plataforma los cambia.',
  cols: {
    clave: 'ciclo_km, ciclo_dias, aviso_pct, iva_pct, mm_llanta_min. La vista flota.v_estado_aceite lee las tres primeras.',
    valor: 'Siempre texto; tipo_dato dice cómo interpretarlo (int, numeric, text, bool).',
  }},
'comun.informe': {
  note: 'Registro de informes y oficios emitidos. El número SRLG no lo asigna la base: lo confirma el responsable y se escribe aquí. Mientras no haya número, el informe es un borrador.',
  cols: {
    numero: "NULL en borradores. Al emitirse, 'INFORME N.º 0014-2026-SRLG'. Único por organización; varios borradores sin número conviven.",
    archivo_id: 'El PDF o Word emitido, guardado en comun.archivo.',
  }},
'comun.cierre_mes': {
  note: 'Meses cerrados de cada organización. Mientras exista la fila, ningún movimiento, orden, compra ni odómetro con fecha en ese mes se puede crear ni cambiar (trigger bloquear_periodo_cerrado). Cada organización cierra el suyo.',
  cols: {
    mes: 'Primer día del mes (2026-09-01). La clave primaria es (org_id, mes).',
    foto_inventario: 'Copia del stock al cerrar, en JSON: prueba de cómo estaba el inventario ese día.',
    huella_sha256: 'Hash de la foto: si alguien la alterara después, la huella ya no coincide.',
  }},
'comun.archivo': {
  note: 'Todo archivo del sistema vive aquí: matrículas escaneadas, revisiones, cédulas, evidencia de incidentes. Una sola tabla polimórfica en vez de un url_archivo suelto en cada entidad.',
  cols: {
    entidad: "Nombre de la tabla dueña ('vehiculo_documento', 'conductor_documento'…). Sin FK, por eso puede servir a cualquiera.",
    entidad_id: 'Id de la fila dueña. Varias filas con el mismo par entidad+entidad_id = un documento escaneado en varias páginas.',
  }},

/* ── CLIENTES ─────────────────────────────────────────────────────── */

'clientes.cliente': {
  note: 'La cooperativa a la que se le presta el servicio (COAC Calceta y las que vengan). Distinta de organizacion: esa es el tenant, esta es el dato comercial que se factura.',
  cols: { ruc: 'Único dentro de la organización.' }},
'clientes.cliente_agencia': {
  note: 'Las sucursales del cliente: Matriz, Manta, Bahía, San Isidro. Es la unidad a la que se asignan vehículos y contra la que se reportan incidentes.',
  cols: { lat: 'Coordenada de la agencia. Sirve para medir distancias contra la última posición del vehículo sin salir a Traccar.' }},
'clientes.contacto': {
  note: 'Personas del cliente con las que se habla. cliente_agencia_id NULL = contacto de la matriz o transversal.' },
'clientes.contrato': {
  note: 'El acuerdo comercial con el cliente. La modalidad de cobro es lo que decide cómo se arma el comprobante.',
  cols: { modalidad_cobro: 'mensual_fijo, por_unidad, por_evento o mixto. Cambia la lógica de facturación, no solo el monto.' }},
'clientes.comprobante': {
  note: 'Factura electrónica al cliente, con los campos que exige el SRI del Ecuador. Desde que se emite queda congelada: el SRI la firmó así. Con cobros no se anula, se emite nota de crédito. El estado parcial/pagado lo calcula la base con pagos y retenciones.',
  cols: {
    secuencial: 'CHAR(9) con ceros a la izquierda. Si llega vacío, la base asigna el siguiente por establecimiento y punto de emisión, sin saltos.',
    estado: 'borrador (editable) → emitido → autorizado → parcial/pagado → anulado. Los totales se validan contra las líneas al salir de borrador.',
    numero_autorizacion: 'Clave de acceso de 49 dígitos que devuelve el SRI. Vacío mientras el comprobante no esté autorizado.',
    ambiente: 'pruebas o produccion. El SRI tiene dos mundos y un comprobante de pruebas nunca debe mezclarse con los reales.',
  }},
'clientes.comprobante_detalle': {
  note: 'Líneas del comprobante, con IVA por línea (0, 5 o 15 %). El desglose por tarifa que pide el XML del SRI sale de la vista v_comprobante_impuestos.',
  cols: { tarifa_iva: 'Porcentaje por línea: un mismo comprobante puede llevar renglones con y sin IVA. Por defecto 15, el IVA general en Ecuador desde abril de 2024.' }},
'clientes.retencion': {
  note: 'Lo que el cliente retiene al pagar (IVA o renta). En Ecuador la retención es un comprobante aparte, por eso no es una columna de la factura.' },
'clientes.pago_cliente': {
  note: 'Abonos del cliente contra un comprobante. Junto con retencion es lo que cierra el saldo.' },

/* ── INVENTARIO ───────────────────────────────────────────────────── */

'inventario.categoria': { note: 'Catálogo de categorías de producto (filtros, lubricantes, llantas…). Se crea desde el formulario del producto con el botón +.' },
'inventario.marca':     { note: 'Catálogo de marcas de repuestos. Igual que categoría: se agrega desde el producto.' },
'inventario.bodega': {
  note: 'Dónde se guarda el stock. Una bodega principal por organización y una maleta por técnico: los repuestos van de la principal a la maleta, y de la maleta a la orden de trabajo.',
  cols: {
    tipo: 'principal, maleta u otra. La base impide que una orden de trabajo consuma de algo que no sea una maleta.',
    responsable_id: 'El técnico dueño de la maleta. Obligatorio en las maletas, y único: un técnico tiene una sola maleta.',
  }},
'inventario.producto': {
  note: 'Los repuestos e insumos se registran aquí a mano, antes de cualquier compra. Los costos los mantiene la base; nadie los edita.',
  cols: {
    tipo: 'inventario o servicio. Un servicio (mano de obra, lavado) no tiene stock y no puede entrar en un movimiento.',
    referencia: 'Número de parte del fabricante. Útil para pedir el repuesto exacto.',
    costo_promedio: 'Promedio ponderado de todas las entradas. Es el costo con el que salen los repuestos en una orden de trabajo.',
    precio_costo_ult: 'Lo que costó la última compra. Sirve para comparar contra el promedio.',
    precio_venta: 'Sin IVA. NULL significa que ese producto no se vende, solo se consume en el taller.',
    stock_min: 'Umbral de reposición: la vista v_stock_bajo_minimo lista lo que está por debajo.',
  }},
'inventario.proveedor': {
  note: 'A quién se le compra. Se crea solo la primera vez que llega una factura suya, con el RUC y la razón social del XML.' },
'inventario.proveedor_producto': {
  note: 'Cómo llama el proveedor a nuestro producto. La primera factura obliga a asignarlo a mano; las siguientes del mismo proveedor lo reconocen solas.',
  cols: {
    codigo_proveedor: 'El codigoPrincipal que viene en el XML de la factura.',
    factor_conversion: 'Cuántas unidades nuestras trae una unidad del proveedor. Si vende cajas de 12 filtros, vale 12; así $24 la caja se compara como $2 el filtro y no parece una subida de precio.',
  }},
'inventario.compra': {
  note: 'La factura del proveedor. Se registra cargando el XML o consultando al SRI con la clave de acceso. Ingresar a bodega es otro documento (un movimiento de ingreso), por líneas y a la bodega que se elija.',
  cols: {
    origen: 'xml, clave_acceso o manual. Las dos primeras exigen todos los datos del SRI y ambiente de producción.',
    clave_acceso: 'Los 49 dígitos del SRI. Única por organización entre las no anuladas: la misma factura no se carga dos veces.',
    estado: 'pendiente hasta que todas sus líneas ingresaron a bodega; entonces la base la marca recibida. Solo se anula si no tiene ingresos.',
  }},
'inventario.compra_detalle': {
  note: 'La línea tal como viene en la factura. Es el historial de precios: una vez ingresada no se toca.',
  cols: {
    producto_id: 'Vacío hasta que alguien lo asigna. Para ingresar a bodega todas las líneas deben tenerlo.',
    costo_unitario_base: 'Lo que costó de verdad cada unidad nuestra: sin IVA, con el descuento y convertido con el factor. Es la cifra que compara la vista v_historial_precios.',
  }},
'inventario.movimiento': {
  note: 'La única puerta al stock. Ingreso, egreso, transferencia, consumo de orden, venta, inventario inicial y ajuste son todos un movimiento con líneas. Al confirmarlo, la base escribe el kardex y el stock en la misma operación, y rechaza cualquier saldo negativo con un mensaje que dice bodega, producto, disponible y pedido.',
  cols: {
    tipo: 'Cada tipo exige sus bodegas: ingreso solo destino, egreso solo origen, transferencia las dos y distintas. Los de tipo orden_trabajo y ajuste los crea la base, no la aplicación.',
    estado: 'borrador → confirmado. Una transferencia a una maleta queda por_confirmar: el stock ya salió del origen y el técnico dueño de la maleta es el único que puede confirmar que la recibió. Anular devuelve lo que salió.',
    numero: 'ING-, EGR-, TRF-, CON-, VEN-, AJU- o INI- más un correlativo por organización. Lo asigna la base.',
    compra_id: 'Si el ingreso viene de una factura, ninguna línea puede pasar de lo facturado.',
  }},
'inventario.movimiento_detalle': {
  note: 'Qué producto y cuánto. En las salidas el costo lo pone la base (promedio de esa bodega); en un ingreso suelto hay que indicarlo.',
  cols: {
    cantidad: 'Positiva salvo en ajustes, donde el signo dice si sobró o faltó.',
    compra_detalle_id: 'De qué línea de la factura viene, para no ingresar más de lo comprado.',
  }},
'inventario.kardex': {
  note: 'El libro de movimientos, línea por línea, con saldo y valor después de cada una. Solo lo escribe la base al confirmar un movimiento: la aplicación no tiene permiso, y un trigger impide editarlo o borrarlo.',
  cols: {
    signo: '+1 entra, −1 sale. La cantidad siempre es positiva.',
    costo_unitario: 'En entradas, el costo de la compra; en salidas, el promedio de la bodega en ese momento.',
    saldo_cantidad: 'Nunca negativo: es la última barrera contra un stock en rojo.',
    documento: 'El número del movimiento, copiado para leer el kardex sin JOIN.',
  }},
'inventario.stock': {
  note: 'Saldo actual por producto y bodega. Es un espejo del último kardex, mantenido por la base; la aplicación solo lo lee.',
  cols: { cantidad: 'CHECK >= 0 y sin permiso de escritura para la app: ni un bug deja el stock negativo.' }},
'inventario.conteo': {
  note: 'Conteo físico de una bodega. Al abrirlo la base copia el stock del sistema y bloquea la bodega; se registra lo contado, cada diferencia lleva su explicación, y lo aprueba una persona distinta de la que contó. Al aprobar, el ajuste se genera solo.',
  cols: {
    estado: 'abierto → contado → aprobado o rechazado. Mientras está abierto o contado, ningún movimiento puede tocar esa bodega.',
    aprobado_por: 'Debe ser distinto de contado_por: quien cuenta no se aprueba a sí mismo.',
  }},
'inventario.conteo_detalle': {
  note: 'Una fila por producto de la bodega: lo que decía el sistema, lo que se contó y la diferencia.',
  cols: {
    cantidad_sistema: 'La carga la base al abrir el conteo y no se edita.',
    observacion: 'Obligatoria cuando hay diferencia. Un faltante sin explicación no se aprueba.',
  }},
'ordenes.orden_trabajo': {
  note: 'El mantenimiento de un vehículo. Los repuestos salen de la maleta del técnico al cerrar la orden, al costo promedio; si no están en la maleta, la orden no cierra. Anularla devuelve los repuestos a la maleta.',
  cols: {
    maleta_id: 'Tiene que ser una maleta, y la del técnico de la orden.',
    km_apertura: 'No puede ser menor que el último kilometraje del vehículo. Abrir la orden pone el vehículo en taller.',
    km_cierre: 'Obligatorio para cerrar. El vehículo vuelve a operativo con este kilometraje y se registra el mantenimiento cumplido.',
    estado: 'Un vehículo no puede tener dos órdenes abiertas.',
  }},
'ordenes.ot_detalle': {
  note: 'Repuestos, servicios y mano de obra de la orden. Solo los repuestos descuentan stock.',
  cols: {
    tipo: 'producto exige producto_id; servicio y mano_obra exigen descripción.',
    costo: 'En repuestos lo pone la base al cerrar, con el costo promedio de la maleta. Lo que se escriba antes se sobreescribe.',
  }},
'inventario.solicitud_compra': {
  note: 'Requisición interna previa a la compra: alguien pide, alguien aprueba, y al ejecutarse se enlaza con la compra que la cubrió.',
  cols: { motivo_rechazo: 'Obligatorio al rechazar.', compra_id: 'Obligatorio al marcarla ejecutada.' }},
'inventario.solicitud_compra_linea': { note: 'Qué y cuánto se pidió.' },

/* ── FLOTA ────────────────────────────────────────────────────────── */

'flota.tipo_vehiculo': {
  note: 'Catálogo: moto, auto, camioneta, camión, bus. Existe desde que el sistema dejó de ser solo de motos.' },
'flota.tipo_servicio': {
  note: 'Catálogo de servicios de mantenimiento. categoria_vehiculo separa lo que aplica a una moto de lo que aplica a un camión.' },
'flota.integracion_traccar': {
  note: 'Credenciales y endpoint de Traccar, una fila por organización. Cada cooperativa puede tener su propio servidor.',
  cols: { token_cifrado: 'Cifrado con pgp_sym_encrypt, no hasheado: el worker necesita el token original para llamar a Traccar. La clave de cifrado vive en el backend, nunca en la base.' }},
'flota.vehiculo': {
  note: 'La unidad. El rastreo no vive aquí: Traccar es la fuente de verdad y de él solo se guarda el enlace y la última posición conocida.',
  cols: {
    placa: 'Única por organización y solo entre vehículos activos: un vehículo dado de baja libera su placa.',
    traccar_device_id: 'Id del dispositivo en Traccar. Único por organización, porque cada una tiene su propio servidor y los ids se repiten entre servidores. Muchos vehículos pueden no tener GPS.',
    gps_lat: 'Caché de la última posición. El histórico completo se consulta contra Traccar, no se replica aquí.',
    ultima_posicion_at: 'Cuándo se refrescó la caché. Si está vieja, el vehículo lleva rato sin reportar.',
    km_actuales: 'Lo mantiene la base con órdenes, viajes y tanqueadas, y nunca retrocede. Un cambio de odómetro se declara aparte.',
    estado: 'Pasa a taller al abrir una orden y vuelve a operativo al cerrarla. baja va de la mano con deleted_at, y un vehículo de baja no se puede usar en nada.',
  }},
'flota.vehiculo_documento': {
  note: 'Matrícula, revisión técnica, SOAT, póliza. El tipo sale del catálogo flota.tipo_documento, así todos escriben igual y la consulta de vencimientos no pierde filas. El escaneo va en central.archivo.',
  cols: {
    tipo_documento_id: 'Debe ser un tipo que aplique a vehículos; la base lo comprueba.',
    vencimiento: 'No hay columna estado: vigente, por vencer o vencido se calcula en la vista flota.v_documento_estado, así nunca queda desactualizado.',
    en_tramite: 'Para el documento que está en renovación y todavía no tiene fecha nueva.',
  }},
'flota.conductor': {
  note: 'El chofer. Separado de central.usuario porque conducir no exige tener cuenta en el sistema.',
  cols: {
    empleado_id: 'Mismo gancho de RRHH que en usuario. Sin FK hasta que exista rrhh.empleado.',
    licencia_vencimiento: 'Indexado por la misma razón que los documentos: es una alerta, no un dato de archivo.',
  }},
'flota.conductor_documento': {
  note: 'Cédula, certificado médico, antecedentes, copia de licencia. Mismo patrón que vehiculo_documento: tipo del catálogo, estado calculado en la vista, escaneo en central.archivo.' },
'flota.tipo_documento': {
  note: 'Catálogo de documentos exigibles, con su ámbito: de vehículo (matrícula, revisión, SOAT) o de conductor (cédula, licencia, certificado médico).',
  cols: { aplica_a: 'vehiculo o conductor. Un trigger impide registrar un documento de conductor en un vehículo, y al revés.' }},
'flota.capacitacion': {
  note: 'Charlas de conducción defensiva y seguridad vial. Se dictan en una agencia de la cooperativa, por eso apunta a flota.agencia.' },
'flota.agencia': {
  note: 'Agencias de la cooperativa (Matriz, Manta, Bahía…). La cooperativa es la organización (tenant), así que sus agencias cuelgan de org_id. Solo una cooperativa cliente tiene agencias (trigger agencia_en_cooperativa): SERLOGIN no es una cooperativa y, para crearlas, indica en cuál. clientes.cliente_agencia queda para la facturación de SERLOGIN.' },
'flota.vehiculo_org': {
  note: 'Organizaciones que han tenido la moto. Es el anclaje de las llaves compuestas (org_id, vehiculo_id) de las tablas hijas: un hecho solo puede ser de una organización que tuvo la moto, y trasladarla no reescribe la historia.' },
'flota.vehiculo_propiedad': {
  note: 'Períodos de cada dueña de la moto, sin solapes. Si vuelve a una cooperativa anterior, se abre un período nuevo. El trigger en_propiedad exige que todo hecho nuevo caiga en un período de su organización.',
  cols: {
    desde: 'Inclusivo. -infinity = desde siempre (moto cargada sin fecha de inicio conocida).',
    hasta: 'Exclusivo: primer día que ya no es suya. NULL = período vigente.',
  }},
'flota.traslado_vehiculo': {
  note: 'El trámite de pasar una moto de una cooperativa a otra. Solo lo escribe flota.trasladar_vehiculo(), que ejecuta SERLOGIN: cierra la asignación, cierra y abre el período, cambia la dueña y registra el evento. Lo ven las dos partes. La moto nace como stock de SERLOGIN y se traslada a la cooperativa; el destino es una cooperativa cliente o SERLOGIN (devolver al stock).',
  cols: { km_al_traslado: 'Kilometraje de la moto al momento del traslado.' }},
'flota.vehiculo_evento': {
  note: 'Bitácora de la moto: baja, retiro a taller, reemplazo, traslado. Reemplaza el CSV de movimientos de flota. Solo se agregan; corregir es agregar otro evento. El evento traslado lleva su traslado_id (y ningún otro tipo lo lleva); la baja de una moto escribe su evento baja sola (trigger baja_evento).',
  cols: { fuente: 'De dónde salió el dato: acta, llamada, panel, sistema…' }},
'flota.capacitacion_asistente': {
  note: 'Quién fue y qué nota sacó. conductor_id es opcional porque asiste gente que no es de la flota.',
  cols: { nombre: 'Se guarda el nombre aunque haya conductor_id: el asistente puede no estar registrado.' }},
'flota.asignacion_vehiculo': {
  note: 'Qué vehículo sirve a qué agencia y con qué conductor. Dos restricciones de exclusión impiden que un vehículo o un conductor estén en dos asignaciones que se crucen en el tiempo; cerrar es poner fecha_fin, no borrar.',
  cols: {
    fecha_fin: 'NULL = asignación vigente.',
    conductor_id: 'Opcional: una moto puede estar sin conductor. Si lo hay, debe estar activo y con licencia vigente; si no, la base rechaza la asignación.',
    motivo_cambio: 'Por qué se movió la unidad. Es lo que permite leer el historial como una historia y no como una lista.',
  }},
'flota.geocerca': {
  note: 'Zonas de control, sincronizadas con Traccar. Un CHECK obliga a que las circulares traigan centro y radio, y las poligonales el polígono.',
  cols: { traccar_geofence_id: 'NULL mientras no se haya creado del lado de Traccar. Cuando existe, único por organización (cada una tiene su servidor).' }},
'flota.alerta_rastreo': {
  note: 'Los eventos que manda Traccar: entrada y salida de geocerca, exceso de velocidad, SOS. El worker los inserta con ON CONFLICT DO NOTHING.',
  cols: {
    vehiculo_id: 'Puede quedar vacío: un GPS que aún no se enlazó no pierde sus alertas; se guardan con el device y se enlazan después.',
    traccar_event_id: 'Idempotencia: único por organización, así un worker reintentado no duplica el evento, y el mismo id en el servidor de otra org no se descarta por error.',
    ocurrido_en: 'Hora del evento según Traccar. created_at es cuándo lo insertó el worker; si el worker se atrasa, solo esta columna dice cuándo pasó.',
    velocidad_kmh: 'Traccar la manda en nudos; la conversión (×1.852) la hace el worker, no la base.',
    procesada: 'Si ya se convirtió en notificación. Indexado junto a org_id: es la consulta del worker.',
  }},
'flota.viaje': {
  note: 'Un recorrido con inicio y fin. La ruta se guarda en GeoJSON: es un resumen para reportes, no el rastro minuto a minuto, que está en Traccar.' },
'flota.llenado_combustible': {
  note: 'Cada tanqueada, en galones porque así se despacha en Ecuador. El rendimiento lo calcula la base con el llenado anterior; un consumo que no cuadra se ve enseguida.',
  cols: {
    km_actual: 'No puede ser menor que el último kilometraje del vehículo; al registrar, actualiza el odómetro del vehículo.',
    km_anterior: 'Lo copia la base del llenado previo del mismo vehículo.',
    rendimiento_km_gal: 'Columna generada: (km_actual − km_anterior) / galones.',
  }},
'flota.regla_mantenimiento': {
  note: 'Cada cuántos kilómetros o días toca un servicio. Dos índices únicos parciales: una regla general por tipo de servicio, y otra más específica por tipo de vehículo que la sustituye.',
  cols: {
    tipo_vehiculo_id: 'NULL = regla que aplica a toda la flota. Con valor = regla propia de ese tipo, que pisa a la general.',
    intervalo_km: 'Un CHECK exige que haya al menos uno de los dos intervalos; una regla sin ninguno no dispararía nunca.',
  }},
'flota.mantenimiento_ejecutado': {
  note: 'Lo que realmente se hizo, frente a lo que la regla mandaba. Es el eslabón que faltaba para saber si la flota está al día.',
  cols: {
    orden_id: 'La OT donde se ejecutó. Opcional: un cambio de aceite en ruta puede no tener OT.',
    proximo_km: 'Se calcula al registrar, con el intervalo de la regla. Guardarlo evita recalcular la proyección en cada consulta.',
  }},

'flota.odometro': {
  note: 'Historial de lecturas de kilometraje con su fuente (GPS, orden o manual). El GPS manda, pero una lectura que retrocede se guarda marcada como incoherente y no baja el kilometraje del vehículo. Solo las coherentes y mayores actualizan flota.vehiculo.km_actuales.',
  cols: {
    fuente: 'gps, orden o manual. Una sola lectura por vehículo, fecha y fuente.',
    incoherente: 'La marca el trigger cuando un GPS es menor al GPS anterior. Se conserva para auditoría.',
    verificado: 'Una persona confirmó la lectura (foto del tablero, por ejemplo).',
  }},
'flota.novedad': {
  note: 'Lo que el conductor o el técnico reporta de una unidad: ruido, falla, desgaste. Siempre va ligada a una moto (el conductor es opcional). Queda abierta hasta que una orden de trabajo la resuelve; entonces se cierra indicando esa orden y quién lo confirmó.',
  cols: {
    urgencia: 'emergencia o rutina, igual que el panel.',
    origen: 'acta del técnico, WhatsApp, la propia orden o registro manual.',
    repuesto_sug_id: 'Repuesto que probablemente la resuelva; alimenta la lista de compra.',
    orden_cierre_id: 'La orden de trabajo que resolvió la novedad. Una novedad cerrada exige fecha de cierre.',
  }},
'flota.modelo_lubricante': {
  note: 'Qué aceite usa cada modelo de moto en cada organización (XTZ 125 → Ipone Katana, Pasola XC115B → Motul Scooter). Se empareja con flota.vehiculo.modelo sin distinguir mayúsculas. No va en tipo_vehiculo porque ese es la categoría (moto, auto…) y no distingue modelos.',
  cols: { modelo: 'Texto del modelo tal como está en flota.vehiculo.modelo; único por organización sin importar mayúsculas.' }},

/* ── INCIDENTES ───────────────────────────────────────────────────── */

'incidentes.incidente': {
  note: 'Robo, colisión, avería, SOS o sospecha. Es la tabla que amarra todo: cliente, agencia, vehículo y conductor, porque en el momento del hecho importan los cuatro.',
  cols: {
    codigo: 'INC-2026-0001. Es el número con el que se habla del caso por teléfono y en los informes; único por organización.',
    vehiculo_id: 'Opcional: hay incidentes de agencia que no involucran una unidad.',
    estado: 'Incluye recuperado y no_recuperado, no solo cerrado: en un robo el desenlace es el dato.',
  }},
'incidentes.incidente_evento': {
  note: 'La línea de tiempo minuto a minuto: llamada a la agencia, aviso a la policía, bloqueo, ubicación. De aquí sale el informe del incidente.',
  cols: { ts: 'Momento del hecho, no de la digitación. Por eso no tiene DEFAULT now(): casi siempre se carga después.' }},
'incidentes.parte_policial': {
  note: 'El parte de la Policía. Puede tardar días, por eso está aparte y no es columna del incidente.',
  cols: { upc: 'Unidad de Policía Comunitaria que atendió.' }},
'incidentes.reporte_ecu911': {
  note: 'La llamada al ECU 911 y su número de reporte. Separada del parte policial porque son dos trámites distintos con tiempos distintos.' },
'incidentes.siniestro': {
  note: 'El reclamo al seguro. incidente_id es opcional: un granizo sobre el patio daña la unidad sin que haya incidente operativo.',
  cols: { incidente_id: 'Opcional a propósito: no todo daño asegurable nace de un incidente.' }},
};

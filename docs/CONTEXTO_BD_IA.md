# Contexto de base de datos — SERLOGIN ERP (para asistentes de IA)

> Pega este archivo completo al inicio de la conversación con otra IA.
> La sección "Referencia de tablas" se regenera desde el catálogo de PostgreSQL con `npm run plano`;
> el resto se mantiene a mano. Fuente de verdad ante cualquier duda: `api-backend/db/ddl_completo.sql`.

## Sistema

SERLOGIN S.A.S. (Ecuador) presta servicio de movilización a cooperativas de ahorro y crédito
(p. ej. COAC Calceta): asigna motos y vehículos con conductor a las agencias de la cooperativa,
los rastrea por GPS (plataforma externa **Traccar**), les da mantenimiento con repuestos de inventario,
gestiona incidentes (robos, colisiones, SOS) y factura: SERLOGIN → cooperativa (`central`) y
facturación electrónica SRI (`clientes`).

## Stack y estado

- PostgreSQL 16, zona horaria `America/Guayaquil`. Local: contenedor Docker `serlogin_db` (`api-backend/docker-compose.yml`) con **dos bases**:
  - **`serlogin_central`** (identidad, COMPARTIDA por varios sistemas): esquemas `central` (organizacion, usuario, credencial, dispositivo, modulo, accion, permiso, rol, rol_permiso, usuario_rol, parametro_config, usuario_evento, audit_log) y `oauth`. DDL: `api-backend/db/central/ddl_central.sql`; RLS y funciones de login: `api-backend/db/central/rls_central.sql`.
  - **`serlogin_erp`** (negocio, v3.2): esquemas `registry` (réplica de organizacion y usuario), `comun` (archivo, notificacion, configuracion_alerta, audit_log, secuencia), `comercial` (plan, plan_modulo, suscripcion, factura_serlogin, factura_detalle, pago), `clientes`, `inventario`, `flota`, `ordenes` (orden_trabajo, ot_detalle; v3.2), `incidentes`. DDL: `api-backend/db/ddl_completo.sql`; RLS: `api-backend/db/rls.sql`.
- **Entre bases no hay FK.** El negocio apunta a `registry.organizacion` / `registry.usuario`, réplicas con los MISMOS ids que central. El backend las escribe (con contexto de plataforma) en la misma operación que crea o modifica el dato en central; `app.replica_organizacion(id)` y `app.replica_usuario(id)` en central devuelven lo que hay que copiar.
- Requiere PostgreSQL 15+ (`UNIQUE NULLS NOT DISTINCT`, `btree_gist`). Pruebas: `npm run db:probar` corre `db/pruebas/integridad_central.sql` y `db/pruebas/integridad.sql`.
- Backend: Node.js + Express (CommonJS) con `pg` (node-postgres) y **SQL crudo, sin ORM**. Se va a reescribir con arquitectura hexagonal.
- En `api-backend/src` quedan referencias a **Prisma**: son legado de la v1, no existe `schema.prisma`. No generes código con Prisma.
- Frontend: Next.js (App Router) + TypeScript + Tailwind.

## Convenciones obligatorias

1. **Multi-tenant por `org_id`** → `registry.organizacion` (réplica de `central.organizacion`), reforzado con **RLS** (ver sección "Row Level Security"). `organizacion.tipo = 'serlogin'` es la plataforma y ve todo. Tablas hijas sin `org_id` heredan el aislamiento de su padre. Aun con RLS, filtra por `org_id` en las consultas.
2. **Contexto de la petición.** Al empezar cada transacción el backend declara `app.org_id` **y `app.usuario_id`** (del JWT): la auditoría, la numeración y las confirmaciones de maleta dependen de ellos.
3. **Nombres** en español, `snake_case`, singular. PK `BIGSERIAL` llamada `<tabla>_id` salvo excepciones visibles en la referencia. **Todas las restricciones tienen nombre** (`ck_`, `uq_`, `ex_`, `fk_`): el backend traduce errores por ese nombre (`err.constraint`).
4. **Enumerados = `TEXT` + `CHECK`**, no tipos `ENUM`. Usa exactamente los valores listados abajo.
5. **Timestamps** `TIMESTAMPTZ`: `created_at` y `updated_at`, este último mantenido por trigger; no lo asignes a mano.
6. **Borrado lógico** (`deleted_at`) solo en `organizacion`, `usuario`, `cliente`, `vehiculo`: nunca `DELETE`; filtra `deleted_at IS NULL`. Sus únicos son parciales `WHERE deleted_at IS NULL`: una baja libera el valor. En `vehiculo`, `estado = 'baja'` ⇔ `deleted_at IS NOT NULL`, y un vehículo de baja no se puede usar en órdenes, viajes, combustible ni asignaciones. Lo demás se **cierra** (fechas fin, estados), no se borra.
7. **Dinero** `NUMERIC(12,2)`; costos unitarios `NUMERIC(14,6)`; cantidades de stock `NUMERIC(14,4)`. Nunca `float`.
8. **Columnas que escribe la base — no las insertes ni actualices:** las `GENERADA` de la referencia; `producto.costo_promedio` y `precio_costo_ult`; `vehiculo.km_actuales` y `estado`; `orden_trabajo.numero`, `movimiento.numero`, `conteo.numero`, `incidente.codigo`, `comercial.factura_serlogin.numero`, `comprobante.secuencial` (pasa `''` y la base numera); `ot_detalle.costo` en repuestos; `llenado_combustible.km_anterior`; `mantenimiento_ejecutado.proximo_km/proxima_fecha`; estados de pago de `comercial.factura_serlogin` y `comprobante`; `compra.estado = 'recibida'`; **todo `registry.*`** (lo escribe la sincronización, no la lógica de negocio).
9. **Secretos:** hash para lo que solo se compara (`credencial.hash_password` bcrypt, `oauth.*_hash`); cifrado `pgp_sym_encrypt` para lo que el sistema debe usar (`integracion_traccar.token_cifrado`). La clave viene del backend, nunca de la base.
10. **Archivos** en `central.archivo`, polimórfica: `entidad` = nombre de tabla sin esquema, `entidad_id` = PK. Varias filas = varias páginas. No agregues columnas `url_*`.
11. **Rastreo GPS:** Traccar es la fuente de verdad; no hay tabla de posiciones. Ids de Traccar únicos **por `org_id`** (cada organización tiene su servidor). Velocidad en km/h (`velocidad_kmh`, Traccar la manda en nudos ×1.852). `alerta_rastreo.vehiculo_id` puede ser NULL (GPS aún no enlazado); `ocurrido_en` obligatoria.
12. **Documentos** de vehículo y conductor usan el catálogo `flota.tipo_documento` (con `aplica_a`). No hay columna `estado`: vigente / por_vencer / vencido lo da la vista `flota.v_documento_estado`.
13. **SQL parametrizado** (`$1, $2…`) siempre. Operaciones de varias tablas dentro de `BEGIN … COMMIT`.

## Inventario: la única puerta al stock

**La aplicación NUNCA escribe `inventario.kardex` ni `inventario.stock`** (no tiene permiso). Todo movimiento de stock es un documento `inventario.movimiento` con líneas en `movimiento_detalle`:

```
tipo                 bodega_origen  bodega_destino  quién lo crea
inventario_inicial        -             sí          app
ingreso                   -             sí          app (con compra_id si viene de factura)
egreso                    sí            -           app (baja, devolución al proveedor)
transferencia             sí            sí          app
venta                     sí            -           app
orden_trabajo             sí (maleta)   -           LA BASE, al cerrar la orden
ajuste                    -             sí          LA BASE, al aprobar un conteo
```

Ciclo: `borrador` (editable) → `UPDATE … SET estado = 'confirmado'` → la base escribe kardex + stock en la misma transacción, bloqueando la fila de stock. Si no alcanza, rechaza con `ck_stock_no_negativo` y un mensaje "Stock insuficiente en <bodega>: disponible X · pedido Y de <producto>". Una transferencia a una **maleta** queda `por_confirmar` (el stock ya salió del origen); solo el técnico responsable de la maleta (`app.usuario_id = bodega.responsable_id`) puede pasarla a `confirmado`. `anulado` devuelve lo que salió. Confirmado o anulado no se editan.

**Flujo del taller:** compra (factura XML/clave de acceso) → `movimiento` tipo `ingreso` con `compra_id` y `compra_detalle_id` por línea, a la(s) bodega(s) que se elija, sin superar lo facturado (la base lo comprueba y marca la compra `recibida` al completarse) → `transferencia` de la bodega `principal` a la `maleta` del técnico → `orden_trabajo` (exige `tecnico_id`, `maleta_id` del mismo técnico, `km_apertura` ≥ km del vehículo; pone el vehículo en `taller`) → al `cerrada` (con `km_cierre`) la base genera el movimiento `orden_trabajo` desde la maleta al costo promedio, escribe `ot_detalle.costo`, devuelve el vehículo a `operativo` y registra `mantenimiento_ejecutado` → lo que sobra vuelve con una `transferencia` maleta→principal. Anular una orden cerrada devuelve los repuestos a la maleta.

**Conteo físico:** `INSERT inventario.conteo(bodega_id)` carga `conteo_detalle` con el stock del sistema y **bloquea la bodega** (ningún movimiento la toca). Se llena `cantidad_contada`; toda diferencia exige `observacion`; `estado = 'contado'`; lo aprueba **otra persona** (`estado = 'aprobado'`) y la base genera y confirma el `ajuste`.

**Costos:** `producto.costo_promedio` es promedio ponderado (lo mantiene la base); las salidas van al promedio de la bodega. `v_historial_precios` compara `compra_detalle.costo_unitario_base` (sin IVA, con descuento, convertido con `proveedor_producto.factor_conversion`) contra la compra anterior del mismo producto.

## Row Level Security

Definida en `api-backend/db/rls.sql` (negocio) y `api-backend/db/central/rls_central.sql` (central). Todas las tablas de ambas bases tienen RLS `ENABLE` + `FORCE`. El rol `serlogin_app` es del clúster: el mismo para las dos bases.

**Conexión del backend.** Usa el rol `serlogin_app` (no superusuario, `NOBYPASSRLS`). Con `postgres` RLS no se aplica.
Declara organización y usuario **en cada transacción**, en modo local, con los datos del JWT (nunca del request):

```js
const client = await pool.connect();
try {
  await client.query('BEGIN');
  await client.query("SELECT set_config('app.org_id', $1, true), set_config('app.usuario_id', $2, true)",
                     [String(req.user.org_id), String(req.user.usuario_id)]);
  // ... consultas ...
  await client.query('COMMIT');
} catch (e) { await client.query('ROLLBACK'); throw e; }
finally { client.release(); }
```

Nunca uses `SET` de sesión: con un pool, la conexión arrastraría la organización al siguiente usuario. Sin `app.org_id` las tablas operativas devuelven 0 filas (falla cerrado).

**Funciones** (esquema `app`, en ambas bases): `app.org_actual()`, `app.usuario_actual()`, `app.es_plataforma()` (en el ERP lee `registry.organizacion`). **El login es contra la base central:** `app.login_buscar(email)` (solo usuarios `activo`; puede devolver varias filas porque el email es único por organización), `app.refresh_buscar(cliente_id, valor_hash)`, `app.cliente_oauth_buscar(client_id)`. Para numerar en el ERP: `comun.siguiente_numero(org_id, clave)`, aunque los triggers ya numeran solos.

**Políticas por tipo de tabla:**

| Tipo | Tablas | Lectura | Escritura |
|---|---|---|---|
| Operativas con `org_id` | ERP: comun.archivo, comun.configuracion_alerta, cliente, cliente_agencia, contrato, comprobante, todo `inventario` (salvo kardex/stock: solo lectura), `flota` e `incidentes` con org_id. Central: usuario | propia | propia (`WITH CHECK` impide crear o mover filas a otra org) |
| Réplicas y lo que SERLOGIN cobra | ERP: registry.organizacion, registry.usuario, comercial.suscripcion, factura_serlogin, factura_detalle, pago, comun.secuencia. Central: organizacion | propia | solo plataforma (secuencia: solo la base) |
| Catálogos | Central: modulo, accion, permiso. ERP: comercial.plan, plan_modulo, tipo_vehiculo, tipo_servicio, tipo_documento | todos, incluso sin contexto | solo plataforma |
| Globales + propios (central) | rol, parametro_config, rol_permiso | globales (`org_id NULL`) y propios | solo propios |
| Hijas sin `org_id` | Central: credencial, dispositivo, refresh_token, token_revocado. ERP: comun.notificacion, contacto, comprobante_detalle, retencion, pago_cliente, compra_detalle, movimiento_detalle, conteo_detalle, solicitud_compra_linea, ot_detalle, vehiculo_documento, conductor_documento, capacitacion_asistente, incidente_evento, parte_policial, reporte_ecu911, usuario_rol | si el padre es visible | si el padre es visible |
| Bitácoras | central.usuario_evento, central.audit_log, comun.audit_log | propia | solo `INSERT`; `UPDATE`/`DELETE` revocados. `kardex` y `stock`: ni siquiera `INSERT` |
| OAuth | credencial_cliente | solo plataforma | solo plataforma |

**Procesos del sistema** (worker de Traccar, tareas programadas): recorren las organizaciones y declaran `app.org_id` de cada una en su propia transacción.

**Lo que RLS no cubre lo cubren las FK compuestas.** Las comprobaciones de FK ignoran RLS, así que toda relación entre tablas con `org_id` es una FK `(org_id, id)` (`fk_<tabla>_<columna>_org`): la base rechaza apuntar a una fila de otra organización.

## Invariantes

**Los garantiza la base:**
- Stock nunca negativo, kardex append-only, stock y kardex escritos solo por la base (ver arriba).
- Una compra no se ingresa por más de lo facturado; ingresada, sus líneas y totales quedan congelados; se anula solo sin ingresos.
- Una orden solo consume de una maleta del técnico de la orden; un vehículo no tiene dos órdenes abiertas; cerrada solo se anula.
- Conteo: bodega bloqueada mientras dura, diferencias con observación, aprobador distinto del contador.
- Kilometraje del vehículo nunca retrocede (órdenes, viajes, tanqueadas lo validan y lo actualizan). Cambio de odómetro: `set_config('flota.cambio_odometro','si',true)` en la misma transacción.
- Sin solapes: asignaciones por vehículo y por conductor (`ex_asignacion_*_solape`), viajes abiertos por vehículo, contratos vigentes por cliente, suscripciones vigentes por organización. Asignar exige conductor activo con licencia vigente.
- Numeración correlativa y sin duplicados por organización (`central.secuencia`, incrementada en la misma transacción).
- Comprobante SRI congelado desde `emitido`; totales validados contra las líneas; cobros solo `autorizado`; pagos + retenciones ≤ total; con cobros no se anula. `factura_serlogin`: pagos ≤ total, estado y `fecha_pago` calculados.
- Incidente cerrado ⇔ `cerrado_en`; agencia coherente con el cliente; código automático.
- Auditoría automática (`central.audit_log`) en organización, usuarios, roles, suscripciones, facturas, pagos, comprobantes, productos, bodegas, compras, movimientos, conteos, órdenes, vehículos, conductores, asignaciones, integración Traccar, incidentes y siniestros, con `app.usuario_id`.
- Padre e hijo de la misma organización en toda relación (FK compuestas `(org_id, id)`).
- Idempotencia de eventos Traccar por `(org_id, traccar_event_id)`; roles y parámetros globales sin duplicar; `geocerca` circular/polígono coherente; `regla_mantenimiento` con al menos un intervalo y única por servicio y tipo de vehículo; `mantenimiento_ejecutado` único por orden y regla.

**NO los garantiza la base (responsabilidad de la aplicación):**
- Que un producto de `tipo = 'servicio'` no aparezca en órdenes como repuesto (el movimiento sí lo rechaza).
- Alertas de stock bajo mínimo y de documentos por vencer (las vistas `v_stock_bajo_minimo`, `v_documento_estado`, `v_mantenimiento_pendiente` las listan; notificar es del backend).
- Enlazar `alerta_rastreo.vehiculo_id` cuando se registre el GPS.

## Flujos → tablas

| Operación | Escrituras (en orden, una transacción) |
|---|---|
| Registrar compra | `compra` (+ `proveedor` y `proveedor_producto` si son nuevos) + `compra_detalle` con `producto_id` asignado |
| Ingresar compra a bodega | `movimiento` tipo `ingreso` (`compra_id`, `bodega_destino_id`) + `movimiento_detalle` (`compra_detalle_id`) → `estado='confirmado'`. La base: kardex, stock, costo promedio, `compra.estado` |
| Enviar a la maleta | `movimiento` tipo `transferencia` (principal → maleta) → `confirmado` (queda `por_confirmar`) → el técnico: `confirmado` |
| Orden de trabajo | `orden_trabajo` (`tecnico_id`, `maleta_id`, `km_apertura`) → `ot_detalle` → `estado='cerrada'`, `km_cierre`. La base: consumo, costos, vehículo, `mantenimiento_ejecutado` |
| Conteo físico | `conteo` → `conteo_detalle.cantidad_contada` (+ `observacion`) → `estado='contado'` → otra persona: `estado='aprobado'`. La base: `ajuste` |
| Asignar vehículo | `UPDATE asignacion_vehiculo SET fecha_fin` de la vigente → `INSERT` nueva |
| Evento Traccar | `INSERT alerta_rastreo (…, traccar_device_id, ocurrido_en) ON CONFLICT (org_id, traccar_event_id) WHERE traccar_event_id IS NOT NULL DO NOTHING` → `UPDATE vehiculo` caché GPS → `notificacion` |
| Incidente | `incidente` (código automático) → `incidente_evento` → `parte_policial` / `reporte_ecu911` / `siniestro` → cerrar con `cerrado_en` |
| Documento escaneado | `vehiculo_documento` / `conductor_documento` (`tipo_documento_id`) → `central.archivo` (una fila por página) |
| Cobro SERLOGIN | `suscripcion` → `factura_serlogin` (numera sola) + `factura_detalle` → `pago` (parciales; la base calcula estado) |
| Facturación SRI | `comprobante` (secuencial automático) + `comprobante_detalle` → `estado='emitido'` → SRI autoriza → `estado='autorizado'` + `numero_autorizacion` → `retencion` / `pago_cliente` |

## Problemas conocidos (no los ocultes al proponer cambios)

- `clientes.comprobante.xml_firmado_url` y `ride_url` siguen como URL suelta (excepción documentada: son archivos del SRI, no escaneos).
- El código actual de `api-backend/src` se conecta como `postgres` a una sola base, no declara `app.org_id`/`app.usuario_id` y escribe stock directo: hay que migrarlo a dos conexiones (central para identidad, erp para negocio), rol `serlogin_app`, sincronización de `registry` y modelo de movimientos.
- `comercial.plan_modulo.modulo_codigo` es texto: el catálogo de módulos está en la base central y no se puede referenciar con FK; el backend lo valida.
- `usuario.empleado_id` y `conductor.empleado_id` sin FK: gancho para un futuro esquema `rrhh`.
- `ordenes.orden_trabajo.vehiculo_id`, `tipo_servicio_id` y `conductor_id` son FK diferidas (`ALTER TABLE` al final del DDL).

## Instrucciones para la IA

- No inventes tablas, columnas ni valores de enumerados: si no están en la referencia, no existen.
- Para mover stock, crea un `movimiento`; nunca escribas `kardex` ni `stock`.
- Identidad (login, usuarios, roles) va contra `serlogin_central`; negocio contra `serlogin_erp`. Al crear o modificar organizaciones o usuarios en central, replica en `registry` en la misma operación.
- Si un cambio de esquema es necesario, propónlo como `ALTER TABLE` compatible con `ddl_completo.sql`, di qué invariantes afecta y agrega el caso que lo demuestra en `api-backend/db/pruebas/integridad.sql`.
- Respeta las convenciones 1–13 sin que te las recuerden.
- Responde en español.

---

## Referencia de tablas

Formato: `columna tipo [PK] [NN] [UQ] [→ esquema.tabla] [GENERADA]`. NN = NOT NULL. UQ = participa en un índice único (puede ser compuesto: ver "Índices únicos").

<!-- GENERADO:INICIO -->

### registry

```text
registry.organizacion — Réplica de central.organizacion, que vive en la base compartida serlogin_central. Está aquí para que el resto pueda apuntarle con claves foráneas (entre bases no hay FK) y para que RLS sepa quién es la plataforma. La escribe el backend al sincronizar, no la aplicación. Una cooperativa nueva nace en central (de ahí su org_id) y aquí solo se registra la réplica, siempre con la plataforma: activa ↔ suspendida, y la baja es estado baja con deleted_at (libera el slug).
  org_id bigint PK
  slug citext NN UQ
  nombre text NN
  tipo text NN
  estado text NN
  deleted_at timestamptz
  sincronizado_en timestamptz NN

registry.usuario — Réplica mínima de central.usuario: lo justo para auditar quién hizo qué, asignar técnicos y responsables de maleta. La contraseña y los roles se quedan en la base central.
  usuario_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  nombres text NN
  email citext NN
  estado text NN
  deleted_at timestamptz
  sincronizado_en timestamptz NN
```

### comun

```text
comun.archivo — Todo archivo del sistema vive aquí: matrículas escaneadas, revisiones, cédulas, evidencia de incidentes. Una sola tabla polimórfica en vez de un url_archivo suelto en cada entidad.
  archivo_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  entidad text NN
  entidad_id bigint NN
  url text NN
  nombre text
  mime text
  bytes bigint
  subido_por bigint
  created_at timestamptz NN

comun.audit_log — Auditoría del negocio: compras, órdenes, movimientos, vehículos, facturas. La escriben triggers con el antes y el después en JSONB, con la organización y el usuario del contexto. La auditoría de identidad (usuarios, roles) está en la base central.
  audit_id bigint PK
  org_id bigint → registry.organizacion
  usuario_id bigint → registry.usuario
  entidad text NN
  entidad_id bigint
  accion text NN
  datos_antes jsonb
  datos_despues jsonb
  ip inet
  created_at timestamptz NN

comun.cierre_mes — Meses cerrados de cada organización. Mientras exista la fila, ningún movimiento, orden, compra ni odómetro con fecha en ese mes se puede crear ni cambiar (trigger bloquear_periodo_cerrado). Cada organización cierra el suyo.
  org_id bigint PK → registry.organizacion
  mes date PK
  fecha_cierre timestamptz NN
  cerrado_por bigint NN
  ordenes integer NN
  unidades_egresadas numeric(14,4) NN
  total_consumo numeric(16,4) NN
  foto_inventario jsonb
  huella_sha256 text
  acta_archivo_id bigint
  created_at timestamptz NN

comun.configuracion_alerta — Quién quiere enterarse de qué y por qué canal.
  config_id bigint PK
  org_id bigint NN → registry.organizacion
  usuario_id bigint
  tipo_evento text NN
  canal text NN
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

comun.informe — Registro de informes y oficios emitidos. El número SRLG no lo asigna la base: lo confirma el responsable y se escribe aquí. Mientras no haya número, el informe es un borrador.
  informe_id bigint PK
  org_id bigint NN UQ → registry.organizacion
  numero text UQ
  tipo text NN
  fecha_emision date NN
  asunto text NN
  estado text NN
  archivo_id bigint
  created_by bigint
  created_at timestamptz NN
  updated_at timestamptz NN

comun.notificacion — Cola de envíos. Se inserta aquí y un worker despacha; el estado dice en qué punto va.
  notificacion_id bigint PK
  usuario_id bigint NN UQ → registry.usuario
  tipo_evento text NN
  canal text NN
  referencia_tipo text
  referencia_id bigint
  dedup_key text UQ
  estado text NN
  intentos integer NN
  created_at timestamptz NN
  updated_at timestamptz NN

comun.parametro — Parámetros del negocio que la Gerencia puede ajustar sin tocar código: ciclo de cambio de aceite, aviso preventivo, IVA y milímetros mínimos de llanta. Son globales (sin org_id): todos los leen, solo la plataforma los cambia.
  clave text PK
  valor text NN
  tipo_dato text NN
  descripcion text
  updated_at timestamptz NN

comun.secuencia — Numeración de documentos por organización: órdenes, movimientos, incidentes, facturas y secuenciales del SRI. comun.siguiente_numero() la incrementa dentro de la misma transacción, así dos usuarios nunca reciben el mismo número y no quedan saltos si algo falla.
  org_id bigint PK → registry.organizacion
  clave text PK
  ultimo bigint NN
```

### comercial

```text
comercial.factura_detalle — Líneas de la factura.
  detalle_id bigint PK
  factura_id bigint NN → comercial.factura_serlogin
  concepto text NN
  cantidad numeric(12,2) NN
  precio_unitario numeric(12,2) NN
  subtotal numeric(12,2) GENERADA

comercial.factura_serlogin — Lo que SERLOGIN le cobra a la cooperativa por el servicio. Distinta de clientes.comprobante, que es lo que la cooperativa factura a los suyos.
  factura_id bigint PK
  org_id bigint NN UQ → registry.organizacion
  suscripcion_id bigint NN
  numero text NN UQ
  subtotal numeric(12,2) NN
  iva numeric(12,2) NN
  total numeric(12,2) GENERADA
  estado text NN
  fecha_emision date NN
  fecha_pago date
  created_at timestamptz NN
  updated_at timestamptz NN

comercial.pago — Abonos contra una factura. Existe porque el estado y la fecha en la factura no soportaban pagos parciales ni reembolsos.
  pago_id bigint PK
  factura_id bigint NN → comercial.factura_serlogin
  monto numeric(12,2) NN
  metodo text NN
  referencia_pasarela text
  fecha timestamptz NN
  registrado_por bigint → registry.usuario
  created_at timestamptz NN

comercial.plan — Los planes comerciales que SERLOGIN vende. El precio de aquí es el vigente; el que se cobró queda congelado en suscripcion.
  plan_id bigint PK
  codigo text NN UQ
  nombre text NN
  precio numeric(12,2) NN
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

comercial.plan_modulo — Qué módulos incluye cada plan. Guarda el código del módulo porque el catálogo de módulos vive en la base central; lo valida el backend.
  pm_id bigint PK
  plan_id bigint NN UQ → comercial.plan
  modulo_codigo text NN UQ

comercial.suscripcion — Una cooperativa contratando un plan. No se pisa al renovar: se cierra con fin y se abre otra. Una restricción de exclusión impide dos vigentes que se crucen.
  suscripcion_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  plan_id bigint NN → comercial.plan
  precio_snapshot numeric(12,2) NN
  inicio date NN
  fin date
  estado text NN
  created_at timestamptz NN
  updated_at timestamptz NN
```

### clientes

```text
clientes.cliente — La cooperativa a la que se le presta el servicio (COAC Calceta y las que vengan). Distinta de organizacion: esa es el tenant, esta es el dato comercial que se factura.
  cliente_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  ruc text NN UQ
  razon_social text NN
  nombre_corto text
  tipo text NN
  direccion text
  telefono text
  email citext
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN
  deleted_at timestamptz

clientes.cliente_agencia — Las sucursales del cliente: Matriz, Manta, Bahía, San Isidro. Es la unidad a la que se asignan vehículos y contra la que se reportan incidentes.
  cliente_agencia_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  cliente_id bigint NN UQ
  nombre text NN UQ
  direccion text
  ciudad text
  provincia text
  lat numeric(9,6)
  lon numeric(9,6)
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

clientes.comprobante — Factura electrónica al cliente, con los campos que exige el SRI del Ecuador. Desde que se emite queda congelada: el SRI la firmó así. Con cobros no se anula, se emite nota de crédito. El estado parcial/pagado lo calcula la base con pagos y retenciones.
  comprobante_id bigint PK
  org_id bigint NN UQ → registry.organizacion
  cliente_id bigint NN
  contrato_id bigint
  tipo text NN UQ
  establecimiento character(3) NN UQ
  punto_emision character(3) NN UQ
  secuencial character(9) NN UQ
  numero_autorizacion text
  fecha_autorizacion timestamptz
  ambiente text NN
  fecha_emision date NN
  subtotal numeric(12,2) NN
  descuento numeric(12,2) NN
  iva numeric(12,2) NN
  total numeric(12,2) NN
  estado text NN
  xml_firmado_url text
  ride_url text
  created_at timestamptz NN
  updated_at timestamptz NN

clientes.comprobante_detalle — Líneas del comprobante, con IVA por línea (0, 5 o 15 %). El desglose por tarifa que pide el XML del SRI sale de la vista v_comprobante_impuestos.
  detalle_id bigint PK
  comprobante_id bigint NN → clientes.comprobante
  codigo text
  concepto text NN
  cantidad numeric(14,4) NN
  precio_unitario numeric(14,6) NN
  descuento numeric(12,2) NN
  tarifa_iva numeric(5,2) NN
  subtotal numeric(12,2) GENERADA
  valor_iva numeric(12,2) GENERADA

clientes.contacto — Personas del cliente con las que se habla. cliente_agencia_id NULL = contacto de la matriz o transversal.
  contacto_id bigint PK
  cliente_id bigint NN → clientes.cliente
  cliente_agencia_id bigint → clientes.cliente_agencia
  nombre text NN
  cargo text
  area text
  telefono text
  email citext
  activo boolean NN
  created_at timestamptz NN

clientes.contrato — El acuerdo comercial con el cliente. La modalidad de cobro es lo que decide cómo se arma el comprobante.
  contrato_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  cliente_id bigint NN
  numero text NN UQ
  fecha_firma date
  inicio date NN
  fin date
  modalidad_cobro text
  monto_base numeric(12,2)
  moneda character(3) NN
  estado text NN
  observaciones text
  created_at timestamptz NN
  updated_at timestamptz NN

clientes.pago_cliente — Abonos del cliente contra un comprobante. Junto con retencion es lo que cierra el saldo.
  pago_id bigint PK
  comprobante_id bigint NN → clientes.comprobante
  monto numeric(12,2) NN
  metodo text NN
  referencia text
  fecha timestamptz NN
  registrado_por bigint → registry.usuario
  created_at timestamptz NN

clientes.retencion — Lo que el cliente retiene al pagar (IVA o renta). En Ecuador la retención es un comprobante aparte, por eso no es una columna de la factura.
  retencion_id bigint PK
  comprobante_id bigint NN → clientes.comprobante
  tipo text NN
  porcentaje numeric(5,2) NN
  base_imponible numeric(12,2) NN
  valor_retenido numeric(12,2) NN
  numero_retencion text
  fecha date NN
  created_at timestamptz NN
```

### inventario

```text
inventario.bodega — Dónde se guarda el stock. Una bodega principal por organización y una maleta por técnico: los repuestos van de la principal a la maleta, y de la maleta a la orden de trabajo.
  bodega_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  codigo text NN UQ
  nombre text NN
  tipo text NN
  responsable_id bigint UQ
  direccion text
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

inventario.categoria — Catálogo de categorías de producto (filtros, lubricantes, llantas…). Se crea desde el formulario del producto con el botón +.
  categoria_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  nombre text NN UQ
  activo boolean NN
  excluida_de_conteo boolean NN

inventario.compra — La factura del proveedor. Se registra cargando el XML o consultando al SRI con la clave de acceso. Ingresar a bodega es otro documento (un movimiento de ingreso), por líneas y a la bodega que se elija.
  compra_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  proveedor_id bigint NN UQ
  origen text NN
  clave_acceso character(49) UQ
  numero_autorizacion text
  fecha_autorizacion timestamptz
  ambiente text
  establecimiento character(3)
  punto_emision character(3)
  secuencial character(9)
  numero_factura text NN UQ
  fecha date NN
  subtotal numeric(12,2) NN
  descuento numeric(12,2) NN
  iva numeric(12,2) NN
  total numeric(12,2) NN
  estado text NN
  registrado_por bigint
  created_at timestamptz NN
  updated_at timestamptz NN

inventario.compra_detalle — La línea tal como viene en la factura. Es el historial de precios: una vez ingresada no se toca.
  detalle_id bigint PK
  compra_id bigint NN → inventario.compra
  producto_id bigint → inventario.producto
  codigo_proveedor text
  descripcion_proveedor text NN
  cantidad numeric(14,4) NN
  precio_unitario numeric(14,6) NN
  descuento numeric(12,2) NN
  total_sin_impuesto numeric(12,2) NN
  tarifa_iva numeric(5,2) NN
  valor_iva numeric(12,2) NN
  factor_conversion numeric(12,4) NN
  cantidad_base numeric(18,4) GENERADA
  costo_unitario_base numeric(18,6) GENERADA

inventario.conteo — Conteo físico de una bodega. Al abrirlo la base copia el stock del sistema y bloquea la bodega; se registra lo contado, cada diferencia lleva su explicación, y lo aprueba una persona distinta de la que contó. Al aprobar, el ajuste se genera solo.
  conteo_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  bodega_id bigint NN UQ
  numero text NN UQ
  estado text NN
  contado_por bigint
  contado_en timestamptz
  aprobado_por bigint
  aprobado_en timestamptz
  observacion text
  created_at timestamptz NN
  updated_at timestamptz NN

inventario.conteo_detalle — Una fila por producto de la bodega: lo que decía el sistema, lo que se contó y la diferencia.
  detalle_id bigint PK
  conteo_id bigint NN UQ → inventario.conteo
  producto_id bigint NN UQ → inventario.producto
  cantidad_sistema numeric(14,4) NN
  cantidad_contada numeric(14,4)
  diferencia numeric(14,4) GENERADA
  observacion text

inventario.kardex — El libro de movimientos, línea por línea, con saldo y valor después de cada una. Solo lo escribe la base al confirmar un movimiento: la aplicación no tiene permiso, y un trigger impide editarlo o borrarlo.
  kardex_id bigint PK
  org_id bigint NN → registry.organizacion
  producto_id bigint NN
  bodega_id bigint NN
  tipo text NN
  signo smallint NN
  cantidad numeric(14,4) NN
  costo_unitario numeric(14,6) NN
  saldo_cantidad numeric(14,4) NN
  saldo_valor numeric(16,4) NN
  movimiento_id bigint NN
  documento text NN
  creado_en timestamptz NN

inventario.marca — Catálogo de marcas de repuestos. Igual que categoría: se agrega desde el producto.
  marca_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  nombre text NN UQ
  activo boolean NN

inventario.movimiento — La única puerta al stock. Ingreso, egreso, transferencia, consumo de orden, venta, inventario inicial y ajuste son todos un movimiento con líneas. Al confirmarlo, la base escribe el kardex y el stock en la misma operación, y rechaza cualquier saldo negativo con un mensaje que dice bodega, producto, disponible y pedido.
  movimiento_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  tipo text NN
  numero text NN UQ
  fecha date NN
  estado text NN
  bodega_origen_id bigint
  bodega_destino_id bigint
  compra_id bigint
  orden_id bigint
  conteo_id bigint
  observacion text
  concepto text
  creado_por bigint
  confirmado_por bigint
  confirmado_en timestamptz
  recibido_por bigint
  recibido_en timestamptz
  created_at timestamptz NN
  updated_at timestamptz NN

inventario.movimiento_detalle — Qué producto y cuánto. En las salidas el costo lo pone la base (promedio de esa bodega); en un ingreso suelto hay que indicarlo.
  detalle_id bigint PK
  movimiento_id bigint NN UQ → inventario.movimiento
  producto_id bigint NN UQ → inventario.producto
  cantidad numeric(14,4) NN
  costo_unitario numeric(14,6)
  compra_detalle_id bigint → inventario.compra_detalle
  precio_venta numeric(12,2)
  observacion text

inventario.producto — Los repuestos e insumos se registran aquí a mano, antes de cualquier compra. Los costos los mantiene la base; nadie los edita.
  producto_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  codigo text NN UQ
  nombre text NN
  tipo text NN
  categoria_id bigint
  marca_id bigint
  referencia text
  unidad_medida text NN
  tarifa_iva numeric(5,2) NN
  costo_promedio numeric(14,6) NN
  precio_costo_ult numeric(14,6) NN
  precio_venta numeric(12,2)
  stock_min numeric(14,4) NN
  stock_max numeric(14,4)
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

inventario.proveedor — A quién se le compra. Se crea solo la primera vez que llega una factura suya, con el RUC y la razón social del XML.
  proveedor_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  ruc text NN UQ
  nombre text NN
  nombre_comercial text
  telefono text
  email citext
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

inventario.proveedor_producto — Cómo llama el proveedor a nuestro producto. La primera factura obliga a asignarlo a mano; las siguientes del mismo proveedor lo reconocen solas.
  proveedor_producto_id bigint PK
  org_id bigint NN → registry.organizacion
  proveedor_id bigint NN UQ
  codigo_proveedor text NN UQ
  descripcion_proveedor text
  producto_id bigint NN
  factor_conversion numeric(12,4) NN
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

inventario.solicitud_compra — Requisición interna previa a la compra: alguien pide, alguien aprueba, y al ejecutarse se enlaza con la compra que la cubrió.
  solicitud_id bigint PK
  org_id bigint NN → registry.organizacion
  solicitante_id bigint NN
  estado text NN
  prioridad text NN
  aprobado_por bigint
  aprobado_en timestamptz
  motivo_rechazo text
  compra_id bigint
  created_at timestamptz NN
  updated_at timestamptz NN

inventario.solicitud_compra_linea — Qué y cuánto se pidió.
  linea_id bigint PK
  solicitud_id bigint NN UQ → inventario.solicitud_compra
  producto_id bigint NN UQ → inventario.producto
  cantidad numeric(14,4) NN

inventario.stock — Saldo actual por producto y bodega. Es un espejo del último kardex, mantenido por la base; la aplicación solo lo lee.
  stock_id bigint PK
  org_id bigint NN → registry.organizacion
  producto_id bigint NN UQ
  bodega_id bigint NN UQ
  cantidad numeric(14,4) NN
  actualizado_en timestamptz NN
```

### flota

```text
flota.agencia — Agencias de la cooperativa (Matriz, Manta, Bahía…). La cooperativa es la organización (tenant), así que sus agencias cuelgan de org_id. Solo una cooperativa cliente tiene agencias (trigger agencia_en_cooperativa): SERLOGIN no es una cooperativa y, para crearlas, indica en cuál. clientes.cliente_agencia queda para la facturación de SERLOGIN.
  agencia_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  nombre text NN UQ
  direccion text
  ciudad text
  provincia text
  lat numeric(9,6)
  lon numeric(9,6)
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

flota.alerta_rastreo — Los eventos que manda Traccar: entrada y salida de geocerca, exceso de velocidad, SOS. El worker los inserta con ON CONFLICT DO NOTHING.
  alerta_id bigint PK
  org_id bigint NN UQ → registry.organizacion
  vehiculo_id bigint
  traccar_device_id text NN
  geocerca_id bigint
  traccar_event_id text UQ
  tipo text NN
  severidad text NN
  lat numeric(9,6)
  lon numeric(9,6)
  velocidad_kmh numeric(6,2)
  ocurrido_en timestamptz NN
  procesada boolean NN
  atendida_por bigint
  atendida_en timestamptz
  created_at timestamptz NN

flota.asignacion_vehiculo — Qué vehículo sirve a qué agencia y con qué conductor. Dos restricciones de exclusión impiden que un vehículo o un conductor estén en dos asignaciones que se crucen en el tiempo; cerrar es poner fecha_fin, no borrar.
  asignacion_id bigint PK
  org_id bigint NN → registry.organizacion
  vehiculo_id bigint NN
  agencia_id bigint
  conductor_id bigint
  fecha_inicio date NN
  fecha_fin date
  motivo_cambio text
  created_at timestamptz NN

flota.capacitacion — Charlas de conducción defensiva y seguridad vial. Se dictan en una agencia de la cooperativa, por eso apunta a flota.agencia.
  cap_id bigint PK
  org_id bigint NN → registry.organizacion
  agencia_id bigint
  tipo text NN
  nombre text NN
  fecha date NN
  lugar text
  instructor text
  created_at timestamptz NN

flota.capacitacion_asistente — Quién fue y qué nota sacó. conductor_id es opcional porque asiste gente que no es de la flota.
  asistente_id bigint PK
  cap_id bigint NN → flota.capacitacion
  conductor_id bigint → flota.conductor
  nombre text NN
  cedula text
  puntaje numeric(5,2)
  aprobado boolean
  vencimiento date
  created_at timestamptz NN

flota.conductor — El chofer. Separado de central.usuario porque conducir no exige tener cuenta en el sistema.
  conductor_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  empleado_id bigint
  cedula text NN UQ
  nombre text NN
  telefono text
  licencia_tipo text
  licencia_numero text
  licencia_vencimiento date
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

flota.conductor_documento — Cédula, certificado médico, antecedentes, copia de licencia. Mismo patrón que vehiculo_documento: tipo del catálogo, estado calculado en la vista, escaneo en central.archivo.
  doc_id bigint PK
  conductor_id bigint NN → flota.conductor
  tipo_documento_id bigint NN → flota.tipo_documento
  numero text
  emitido_en date
  vencimiento date
  en_tramite boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

flota.geocerca — Zonas de control, sincronizadas con Traccar. Un CHECK obliga a que las circulares traigan centro y radio, y las poligonales el polígono.
  geocerca_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  traccar_geofence_id text UQ
  nombre text NN
  tipo_geocerca text NN
  centro_lat numeric(9,6)
  centro_lon numeric(9,6)
  radio numeric(10,2)
  poligono jsonb
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

flota.integracion_traccar — Credenciales y endpoint de Traccar, una fila por organización. Cada cooperativa puede tener su propio servidor.
  integracion_id bigint PK
  org_id bigint NN UQ → registry.organizacion
  base_url text NN
  usuario text
  token_cifrado bytea
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

flota.llenado_combustible — Cada tanqueada, en galones porque así se despacha en Ecuador. El rendimiento lo calcula la base con el llenado anterior; un consumo que no cuadra se ve enseguida.
  llenado_id bigint PK
  org_id bigint NN → registry.organizacion
  vehiculo_id bigint NN
  conductor_id bigint
  km_actual integer NN
  km_anterior integer
  galones numeric(8,3) NN
  costo_total numeric(12,2) NN
  rendimiento_km_gal numeric(8,2) GENERADA
  estacion text
  fecha timestamptz NN
  created_at timestamptz NN

flota.mantenimiento_ejecutado — Lo que realmente se hizo, frente a lo que la regla mandaba. Es el eslabón que faltaba para saber si la flota está al día.
  mant_id bigint PK
  org_id bigint NN → registry.organizacion
  vehiculo_id bigint NN
  regla_id bigint UQ
  orden_id bigint UQ
  km_ejecucion integer NN
  fecha date NN
  proximo_km integer
  proxima_fecha date
  created_at timestamptz NN

flota.modelo_lubricante — Qué aceite usa cada modelo de moto en cada organización (XTZ 125 → Ipone Katana, Pasola XC115B → Motul Scooter). Se empareja con flota.vehiculo.modelo sin distinguir mayúsculas. No va en tipo_vehiculo porque ese es la categoría (moto, auto…) y no distingue modelos.
  modelo_lubricante_id bigint PK
  org_id bigint NN UQ → registry.organizacion
  modelo citext NN UQ
  producto_id bigint NN
  created_at timestamptz NN

flota.novedad — Lo que el conductor o el técnico reporta de una unidad: ruido, falla, desgaste. Siempre va ligada a una moto (el conductor es opcional). Queda abierta hasta que una orden de trabajo la resuelve; entonces se cierra indicando esa orden y quién lo confirmó.
  novedad_id bigint PK
  org_id bigint NN → registry.organizacion
  vehiculo_id bigint NN
  conductor_id bigint
  fecha date NN
  descripcion text NN
  urgencia text NN
  repuesto_sug_id bigint
  origen text
  estado text NN
  orden_cierre_id bigint
  cerrado_por bigint
  cerrado_en timestamptz
  created_by bigint
  created_at timestamptz NN
  updated_at timestamptz NN

flota.odometro — Historial de lecturas de kilometraje con su fuente (GPS, orden o manual). El GPS manda, pero una lectura que retrocede se guarda marcada como incoherente y no baja el kilometraje del vehículo. Solo las coherentes y mayores actualizan flota.vehiculo.km_actuales.
  odometro_id bigint PK
  org_id bigint NN → registry.organizacion
  vehiculo_id bigint NN UQ
  fecha date NN UQ
  km integer NN
  fuente text NN UQ
  reportado_por bigint
  foto_url text
  verificado boolean NN
  incoherente boolean NN
  nota text
  created_at timestamptz NN

flota.regla_mantenimiento — Cada cuántos kilómetros o días toca un servicio. Dos índices únicos parciales: una regla general por tipo de servicio, y otra más específica por tipo de vehículo que la sustituye.
  regla_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  tipo_servicio_id bigint NN UQ → flota.tipo_servicio
  tipo_vehiculo_id bigint UQ → flota.tipo_vehiculo
  intervalo_km integer
  intervalo_dias integer
  activo boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

flota.tipo_documento — Catálogo de documentos exigibles, con su ámbito: de vehículo (matrícula, revisión, SOAT) o de conductor (cédula, licencia, certificado médico).
  tipo_documento_id bigint PK
  codigo text NN UQ
  nombre text NN
  aplica_a text NN
  activo boolean NN

flota.tipo_servicio — Catálogo de servicios de mantenimiento. categoria_vehiculo separa lo que aplica a una moto de lo que aplica a un camión.
  tipo_servicio_id bigint PK
  codigo text NN UQ
  nombre text NN
  categoria_vehiculo text
  activo boolean NN

flota.tipo_vehiculo — Catálogo: moto, auto, camioneta, camión, bus. Existe desde que el sistema dejó de ser solo de motos.
  tipo_vehiculo_id bigint PK
  codigo text NN UQ
  nombre text NN
  categoria text NN
  activo boolean NN

flota.traslado_vehiculo — El trámite de pasar una moto de una cooperativa a otra. Solo lo escribe flota.trasladar_vehiculo(), que ejecuta SERLOGIN: cierra la asignación, cierra y abre el período, cambia la dueña y registra el evento. Lo ven las dos partes. La moto nace como stock de SERLOGIN y se traslada a la cooperativa; el destino es una cooperativa cliente o SERLOGIN (devolver al stock).
  traslado_id bigint PK
  vehiculo_id bigint NN → flota.vehiculo
  org_origen_id bigint NN → registry.organizacion
  org_destino_id bigint NN → registry.organizacion
  fecha_efectiva date NN
  km_al_traslado integer NN
  motivo text NN
  estado text NN
  solicitado_por bigint → registry.usuario
  ejecutado_por bigint → registry.usuario
  created_at timestamptz NN

flota.vehiculo — La unidad. El rastreo no vive aquí: Traccar es la fuente de verdad y de él solo se guarda el enlace y la última posición conocida.
  vehiculo_id bigint PK
  org_id bigint NN UQ → registry.organizacion
  tipo_vehiculo_id bigint NN → flota.tipo_vehiculo
  placa text NN UQ
  numero_unidad integer
  color text
  marca text
  modelo text
  anio integer
  chasis text
  motor text
  cilindraje integer
  km_actuales integer NN
  estado text NN
  traccar_device_id text UQ
  gps_imei text
  gps_lat numeric(9,6)
  gps_lon numeric(9,6)
  ultima_posicion_at timestamptz
  created_at timestamptz NN
  updated_at timestamptz NN
  deleted_at timestamptz

flota.vehiculo_documento — Matrícula, revisión técnica, SOAT, póliza. El tipo sale del catálogo flota.tipo_documento, así todos escriben igual y la consulta de vencimientos no pierde filas. El escaneo va en central.archivo.
  doc_id bigint PK
  vehiculo_id bigint NN → flota.vehiculo
  tipo_documento_id bigint NN → flota.tipo_documento
  numero text
  emitido_en date
  vencimiento date
  en_tramite boolean NN
  created_at timestamptz NN
  updated_at timestamptz NN

flota.vehiculo_evento — Bitácora de la moto: baja, retiro a taller, reemplazo, traslado. Reemplaza el CSV de movimientos de flota. Solo se agregan; corregir es agregar otro evento. El evento traslado lleva su traslado_id (y ningún otro tipo lo lleva); la baja de una moto escribe su evento baja sola (trigger baja_evento).
  evento_id bigint PK
  org_id bigint NN → registry.organizacion
  vehiculo_id bigint NN
  tipo text NN
  fecha date NN
  motivo text NN
  fuente text NN
  traslado_id bigint → flota.traslado_vehiculo
  created_by bigint → registry.usuario
  created_at timestamptz NN

flota.vehiculo_org — Organizaciones que han tenido la moto. Es el anclaje de las llaves compuestas (org_id, vehiculo_id) de las tablas hijas: un hecho solo puede ser de una organización que tuvo la moto, y trasladarla no reescribe la historia.
  org_id bigint PK → registry.organizacion
  vehiculo_id bigint PK → flota.vehiculo
  created_at timestamptz NN

flota.vehiculo_propiedad — Períodos de cada dueña de la moto, sin solapes. Si vuelve a una cooperativa anterior, se abre un período nuevo. El trigger en_propiedad exige que todo hecho nuevo caiga en un período de su organización.
  propiedad_id bigint PK
  vehiculo_id bigint NN UQ
  org_id bigint NN
  desde date NN
  hasta date
  traslado_id bigint → flota.traslado_vehiculo
  created_at timestamptz NN

flota.viaje — Un recorrido con inicio y fin. La ruta se guarda en GeoJSON: es un resumen para reportes, no el rastro minuto a minuto, que está en Traccar.
  viaje_id bigint PK
  org_id bigint NN → registry.organizacion
  vehiculo_id bigint NN UQ
  conductor_id bigint
  agencia_id bigint
  km_inicio integer
  km_fin integer
  origen text
  destino text
  ruta_geojson jsonb
  inicio_at timestamptz NN
  fin_at timestamptz
  created_at timestamptz NN
```

### ordenes

```text
ordenes.orden_trabajo — El mantenimiento de un vehículo. Los repuestos salen de la maleta del técnico al cerrar la orden, al costo promedio; si no están en la maleta, la orden no cierra. Anularla devuelve los repuestos a la maleta.
  orden_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  numero text NN UQ
  vehiculo_id bigint NN UQ
  tipo_servicio_id bigint NN → flota.tipo_servicio
  tecnico_id bigint NN
  maleta_id bigint NN
  conductor_id bigint
  estado text NN
  km_apertura integer NN
  km_cierre integer
  fecha_apertura timestamptz NN
  fecha_cierre timestamptz
  mm_llanta_del numeric(4,1)
  mm_llanta_tra numeric(4,1)
  bateria_v numeric(5,2)
  compresion_psi numeric(6,2)
  bujia_kohm numeric(6,2)
  tecnico_externo text
  acta_archivo_id bigint
  incompleta boolean NN
  observacion text
  created_at timestamptz NN
  updated_at timestamptz NN

ordenes.ot_detalle — Repuestos, servicios y mano de obra de la orden. Solo los repuestos descuentan stock.
  detalle_id bigint PK
  orden_id bigint NN UQ → ordenes.orden_trabajo
  tipo text NN
  producto_id bigint UQ → inventario.producto
  descripcion text
  cantidad numeric(14,4) NN
  costo numeric(14,6) NN
```

### incidentes

```text
incidentes.incidente — Robo, colisión, avería, SOS o sospecha. Es la tabla que amarra todo: cliente, agencia, vehículo y conductor, porque en el momento del hecho importan los cuatro.
  incidente_id bigint PK UQ
  org_id bigint NN UQ → registry.organizacion
  codigo text NN UQ
  cliente_id bigint
  cliente_agencia_id bigint
  vehiculo_id bigint
  conductor_id bigint
  tipo text NN
  severidad text NN
  estado text NN
  lat numeric(9,6)
  lon numeric(9,6)
  descripcion text
  detectado_en timestamptz NN
  cerrado_en timestamptz
  detectado_por bigint
  created_at timestamptz NN
  updated_at timestamptz NN

incidentes.incidente_evento — La línea de tiempo minuto a minuto: llamada a la agencia, aviso a la policía, bloqueo, ubicación. De aquí sale el informe del incidente.
  evento_id bigint PK
  incidente_id bigint NN → incidentes.incidente
  ts timestamptz NN
  tipo text NN
  descripcion text NN
  creado_por bigint → registry.usuario
  created_at timestamptz NN

incidentes.parte_policial — El parte de la Policía. Puede tardar días, por eso está aparte y no es columna del incidente.
  parte_id bigint PK
  incidente_id bigint NN → incidentes.incidente
  numero_parte text
  upc text
  oficial text
  fecha timestamptz
  observaciones text
  created_at timestamptz NN

incidentes.reporte_ecu911 — La llamada al ECU 911 y su número de reporte. Separada del parte policial porque son dos trámites distintos con tiempos distintos.
  reporte_id bigint PK
  incidente_id bigint NN → incidentes.incidente
  numero_reporte text
  categoria text
  fecha_llamada timestamptz
  observaciones text
  created_at timestamptz NN

incidentes.siniestro — El reclamo al seguro. incidente_id es opcional: un granizo sobre el patio daña la unidad sin que haya incidente operativo.
  siniestro_id bigint PK
  org_id bigint NN → registry.organizacion
  incidente_id bigint
  vehiculo_id bigint NN
  aseguradora text
  poliza text
  fecha date NN
  monto_reclamado numeric(12,2)
  estado_reclamo text NN
  created_at timestamptz NN
  updated_at timestamptz NN
```

## Valores permitidos (CHECK)

```text
clientes.cliente.tipo: juridico | natural
clientes.cliente_agencia: (lat >= ('-90'::integer)) AND (lat <= (90))
clientes.cliente_agencia: (lon >= ('-180'::integer)) AND (lon <= (180))
clientes.comprobante: (estado <> ALL (ARRAY['autorizado', 'parcial', 'pagado'])) OR (numero_autorizacion IS NOT NULL)
clientes.comprobante.ambiente: pruebas | produccion
clientes.comprobante: descuento >= (0)
clientes.comprobante: establecimiento ~ '^[0-9]{3}$'
clientes.comprobante.estado: borrador | emitido | autorizado | parcial | pagado | anulado
clientes.comprobante: iva >= (0)
clientes.comprobante: punto_emision ~ '^[0-9]{3}$'
clientes.comprobante: secuencial ~ '^[0-9]{9}$'
clientes.comprobante: subtotal >= (0)
clientes.comprobante.tipo: factura | nota_credito | nota_debito | liquidacion | retencion
clientes.comprobante: total = (subtotal + iva)
clientes.comprobante_detalle: (tarifa_iva >= (0)) AND (tarifa_iva <= (100))
clientes.comprobante_detalle: cantidad > (0)
clientes.comprobante_detalle: descuento <= round((cantidad * precio_unitario), 2)
clientes.comprobante_detalle: descuento >= (0)
clientes.comprobante_detalle: precio_unitario >= (0)
clientes.contrato: (fin IS NULL) OR (fin >= inicio)
clientes.contrato.estado: borrador | vigente | suspendido | terminado
clientes.contrato.modalidad_cobro: mensual_fijo | por_unidad | por_evento | mixto
clientes.contrato: monto_base >= (0)
clientes.pago_cliente.metodo: efectivo | transferencia | cheque | tarjeta | otro
clientes.pago_cliente: monto > (0)
clientes.retencion: (porcentaje >= (0)) AND (porcentaje <= (100))
clientes.retencion: abs((round(((base_imponible * porcentaje) / (100)), 2) - valor_retenido)) <= 0.01
clientes.retencion: base_imponible >= (0)
clientes.retencion.tipo: iva | renta
comercial.factura_detalle: cantidad > (0)
comercial.factura_detalle: precio_unitario >= (0)
comercial.factura_serlogin.estado: emitida | pagada | parcial | anulada | vencida
comercial.factura_serlogin: iva >= (0)
comercial.factura_serlogin: subtotal >= (0)
comercial.pago.metodo: efectivo | transferencia | tarjeta | cheque | otro
comercial.pago: monto > (0)
comercial.plan: precio >= (0)
comercial.suscripcion: (fin IS NULL) OR (fin >= inicio)
comercial.suscripcion.estado: vigente | pausada | cancelada | vencida
comercial.suscripcion: precio_snapshot >= (0)
comun.audit_log.accion: insert | update | delete | login | logout | otro
comun.cierre_mes: EXTRACT(day FROM mes) = (1)
comun.configuracion_alerta.canal: push | email | sms | in_app
comun.informe.estado: borrador | emitido | anulado
comun.notificacion: (intentos >= 0) AND (intentos <= 10)
comun.notificacion.canal: push | email | sms | in_app
comun.notificacion.estado: pendiente | enviada | fallida | descartada
comun.parametro.tipo_dato: int | numeric | text | bool
comun.secuencia: ultimo >= 0
flota.agencia: (lat >= ('-90'::integer)) AND (lat <= (90))
flota.agencia: (lon >= ('-180'::integer)) AND (lon <= (180))
flota.alerta_rastreo: (lat >= ('-90'::integer)) AND (lat <= (90))
flota.alerta_rastreo: (lon >= ('-180'::integer)) AND (lon <= (180))
flota.alerta_rastreo.severidad: baja | media | alta | critica
flota.alerta_rastreo.tipo: geocerca_in | geocerca_out | velocidad | encendido | apagado | sos | otro
flota.alerta_rastreo: velocidad_kmh >= (0)
flota.asignacion_vehiculo: (fecha_fin IS NULL) OR (fecha_fin >= fecha_inicio)
flota.capacitacion_asistente: (puntaje >= (0)) AND (puntaje <= (100))
flota.conductor: cedula ~ '^[0-9]{10}$'
flota.conductor_documento: (emitido_en IS NULL) OR (vencimiento IS NULL) OR (vencimiento >= emitido_en)
flota.geocerca: ((tipo_geocerca = 'circular') AND (centro_lat IS NOT NULL) AND (centro_lon IS NOT NULL) AND (radio IS NOT NULL)) OR ((tipo_geocerca = 'poligono') AND (poligono IS NOT NULL))
flota.geocerca: (centro_lat >= ('-90'::integer)) AND (centro_lat <= (90))
flota.geocerca: (centro_lon >= ('-180'::integer)) AND (centro_lon <= (180))
flota.geocerca: radio > (0)
flota.geocerca.tipo_geocerca: circular | poligono
flota.llenado_combustible: costo_total >= (0)
flota.llenado_combustible: galones > (0)
flota.llenado_combustible: km_actual >= 0
flota.mantenimiento_ejecutado: km_ejecucion >= 0
flota.novedad: (estado = 'cerrada') = (cerrado_en IS NOT NULL)
flota.novedad.estado: abierta | cerrada
flota.novedad.origen: acta | whatsapp | orden | manual
flota.novedad.urgencia: emergencia | rutina
flota.odometro.fuente: gps | orden | manual
flota.odometro: km >= 0
flota.regla_mantenimiento: (intervalo_km IS NOT NULL) OR (intervalo_dias IS NOT NULL)
flota.regla_mantenimiento: intervalo_dias > 0
flota.regla_mantenimiento: intervalo_km > 0
flota.tipo_documento.aplica_a: vehiculo | conductor
flota.tipo_servicio.categoria_vehiculo: moto | auto | camioneta | camion | bus | otro
flota.tipo_vehiculo.categoria: moto | auto | camioneta | camion | bus | otro
flota.traslado_vehiculo: btrim(motivo) <> ''
flota.traslado_vehiculo.estado: solicitado | ejecutado | anulado
flota.traslado_vehiculo: km_al_traslado >= 0
flota.traslado_vehiculo: org_origen_id <> org_destino_id
flota.vehiculo: (anio >= 1900) AND (anio <= 2100)
flota.vehiculo: (estado = 'baja') = (deleted_at IS NOT NULL)
flota.vehiculo: (gps_lat >= ('-90'::integer)) AND (gps_lat <= (90))
flota.vehiculo: (gps_lon >= ('-180'::integer)) AND (gps_lon <= (180))
flota.vehiculo: cilindraje > 0
flota.vehiculo.estado: operativo | taller | no_operativa | baja
flota.vehiculo: km_actuales >= 0
flota.vehiculo_documento: (emitido_en IS NULL) OR (vencimiento IS NULL) OR (vencimiento >= emitido_en)
flota.vehiculo_evento: (tipo = 'traslado') = (traslado_id IS NOT NULL)
flota.vehiculo_evento: btrim(fuente) <> ''
flota.vehiculo_evento: btrim(motivo) <> ''
flota.vehiculo_evento.tipo: baja | retiro_taller | reemplazo | traslado
flota.vehiculo_propiedad: (hasta IS NULL) OR (hasta > desde)
flota.viaje: fin_at >= inicio_at
flota.viaje: km_fin >= km_inicio
flota.viaje: km_inicio >= 0
incidentes.incidente: (cerrado_en IS NULL) OR (cerrado_en >= detectado_en)
incidentes.incidente: (estado = ANY (ARRAY['cerrado', 'recuperado', 'no_recuperado'])) = (cerrado_en IS NOT NULL)
incidentes.incidente: (lat >= ('-90'::integer)) AND (lat <= (90))
incidentes.incidente: (lon >= ('-180'::integer)) AND (lon <= (180))
incidentes.incidente.estado: abierto | en_gestion | cerrado | recuperado | no_recuperado
incidentes.incidente.severidad: baja | media | alta | critica
incidentes.incidente.tipo: robo | colision | averia | sospecha | sos | otro
incidentes.siniestro.estado_reclamo: abierto | en_proceso | pagado | rechazado | cerrado
incidentes.siniestro: monto_reclamado >= (0)
inventario.bodega: (tipo <> 'maleta') OR (responsable_id IS NOT NULL)
inventario.bodega.tipo: principal | maleta | otra
inventario.compra: (establecimiento IS NULL) OR (numero_factura = (((((establecimiento) || '-') || (punto_emision)) || '-') || (secuencial)))
inventario.compra: (origen = 'manual') OR ((clave_acceso IS NOT NULL) AND (numero_autorizacion IS NOT NULL) AND (establecimiento IS NOT NULL) AND (punto_emision IS NOT NULL) AND (secuencial IS NOT NULL) AND (ambiente = 'produccion'))
inventario.compra.ambiente: pruebas | produccion
inventario.compra: clave_acceso ~ '^[0-9]{49}$'
inventario.compra: descuento >= (0)
inventario.compra: establecimiento ~ '^[0-9]{3}$'
inventario.compra.estado: pendiente | recibida | anulada
inventario.compra: iva >= (0)
inventario.compra.origen: xml | clave_acceso | manual
inventario.compra: punto_emision ~ '^[0-9]{3}$'
inventario.compra: secuencial ~ '^[0-9]{9}$'
inventario.compra: subtotal >= (0)
inventario.compra: total >= (0)
inventario.compra_detalle: (tarifa_iva >= (0)) AND (tarifa_iva <= (100))
inventario.compra_detalle: abs((round(((cantidad * precio_unitario) - descuento), 2) - total_sin_impuesto)) <= 0.01
inventario.compra_detalle: cantidad > (0)
inventario.compra_detalle: descuento >= (0)
inventario.compra_detalle: factor_conversion > (0)
inventario.compra_detalle: precio_unitario >= (0)
inventario.compra_detalle: total_sin_impuesto >= (0)
inventario.compra_detalle: valor_iva >= (0)
inventario.conteo: (aprobado_por IS NULL) OR (aprobado_por <> contado_por)
inventario.conteo.estado: abierto | contado | aprobado | rechazado
inventario.conteo_detalle: cantidad_contada >= (0)
inventario.kardex: cantidad > (0)
inventario.kardex: costo_unitario >= (0)
inventario.kardex: saldo_cantidad >= (0)
inventario.kardex.signo: 1 | -1::integer
inventario.kardex.tipo: inventario_inicial | ingreso | egreso | transferencia | orden_trabajo | venta | ajuste
inventario.movimiento: ((compra_id IS NULL) OR (tipo = 'ingreso')) AND ((orden_id IS NULL) OR (tipo = 'orden_trabajo')) AND ((conteo_id IS NULL) OR (tipo = 'ajuste'))
inventario.movimiento: ((tipo = ANY (ARRAY['inventario_inicial', 'ingreso'])) AND (bodega_destino_id IS NOT NULL) AND (bodega_origen_id IS NULL)) OR ((tipo = ANY (ARRAY['egreso', 'orden_trabajo', 'venta'])) AND (bodega_origen_id IS NOT NULL) AND (bodega_destino_id IS NULL)) OR ((tipo = 'transferencia') AND (bodega_origen_id IS NOT NULL) AND (bodega_destino_id IS NOT NULL) AND (bodega_origen_id <> bodega_destino_id)) OR ((tipo = 'ajuste') AND (bodega_origen_id IS NULL) AND (bodega_destino_id IS NOT NULL))
inventario.movimiento: (estado <> 'por_confirmar') OR (tipo = 'transferencia')
inventario.movimiento.estado: borrador | por_confirmar | confirmado | anulado
inventario.movimiento.tipo: inventario_inicial | ingreso | egreso | transferencia | orden_trabajo | venta | ajuste
inventario.movimiento_detalle: cantidad <> (0)
inventario.movimiento_detalle: costo_unitario >= (0)
inventario.movimiento_detalle: precio_venta >= (0)
inventario.producto: (stock_max IS NULL) OR (stock_max >= stock_min)
inventario.producto: (tarifa_iva >= (0)) AND (tarifa_iva <= (100))
inventario.producto: costo_promedio >= (0)
inventario.producto: precio_costo_ult >= (0)
inventario.producto: precio_venta >= (0)
inventario.producto: stock_min >= (0)
inventario.producto.tipo: inventario | servicio
inventario.producto.unidad_medida: unidad | par | juego | litro | galon | kilogramo | metro
inventario.proveedor: ruc ~ '^[0-9]{10,13}$'
inventario.proveedor_producto: factor_conversion > (0)
inventario.solicitud_compra: (estado <> 'ejecutada') OR (compra_id IS NOT NULL)
inventario.solicitud_compra: (estado <> 'rechazada') OR (motivo_rechazo IS NOT NULL)
inventario.solicitud_compra.estado: pendiente | aprobada | rechazada | ejecutada
inventario.solicitud_compra.prioridad: baja | normal | alta | urgente
inventario.solicitud_compra_linea: cantidad > (0)
inventario.stock: cantidad >= (0)
ordenes.orden_trabajo: (estado <> 'cerrada') OR ((km_cierre IS NOT NULL) AND (fecha_cierre IS NOT NULL))
ordenes.orden_trabajo: (fecha_cierre IS NULL) OR (fecha_cierre >= fecha_apertura)
ordenes.orden_trabajo: bateria_v > (0)
ordenes.orden_trabajo: bujia_kohm >= (0)
ordenes.orden_trabajo: compresion_psi > (0)
ordenes.orden_trabajo.estado: abierta | en_proceso | cerrada | anulada
ordenes.orden_trabajo: km_apertura >= 0
ordenes.orden_trabajo: km_cierre >= km_apertura
ordenes.orden_trabajo: mm_llanta_del > (0)
ordenes.orden_trabajo: mm_llanta_tra > (0)
ordenes.ot_detalle: ((tipo = 'producto') AND (producto_id IS NOT NULL)) OR ((tipo = ANY (ARRAY['servicio', 'mano_obra'])) AND (descripcion IS NOT NULL) AND (producto_id IS NULL))
ordenes.ot_detalle: cantidad > (0)
ordenes.ot_detalle: costo >= (0)
ordenes.ot_detalle.tipo: producto | servicio | mano_obra
registry.organizacion.estado: activa | suspendida | baja
registry.organizacion.tipo: serlogin | segurimax | cliente
registry.usuario.estado: activo | inactivo | bloqueado
```

## Índices únicos

```text
clientes.cliente (org_id, cliente_id)
clientes.cliente (org_id, ruc) WHERE (deleted_at IS NULL)
clientes.cliente_agencia (cliente_id, nombre)
clientes.cliente_agencia (org_id, cliente_agencia_id)
clientes.comprobante (org_id, establecimiento, punto_emision, secuencial, tipo)
clientes.contrato (org_id, contrato_id)
clientes.contrato (org_id, numero)
comercial.factura_serlogin (org_id, numero)
comercial.plan (codigo)
comercial.plan_modulo (plan_id, modulo_codigo)
comercial.suscripcion (org_id, suscripcion_id)
comun.archivo (org_id, archivo_id)
comun.informe (org_id, numero)
comun.notificacion (usuario_id, dedup_key) WHERE (dedup_key IS NOT NULL)
flota.agencia (org_id, agencia_id)
flota.agencia (org_id, nombre)
flota.alerta_rastreo (org_id, traccar_event_id) WHERE (traccar_event_id IS NOT NULL)
flota.conductor (org_id, cedula)
flota.conductor (org_id, conductor_id)
flota.geocerca (org_id, geocerca_id)
flota.geocerca (org_id, traccar_geofence_id) WHERE (traccar_geofence_id IS NOT NULL)
flota.integracion_traccar (org_id)
flota.mantenimiento_ejecutado (orden_id, regla_id) WHERE ((orden_id IS NOT NULL) AND (regla_id IS NOT NULL))
flota.modelo_lubricante (org_id, modelo)
flota.odometro (vehiculo_id, fecha, fuente)
flota.regla_mantenimiento (org_id, regla_id)
flota.regla_mantenimiento (org_id, tipo_servicio_id, tipo_vehiculo_id) NULLS NOT DISTINCT
flota.tipo_documento (codigo)
flota.tipo_servicio (codigo)
flota.tipo_vehiculo (codigo)
flota.vehiculo (org_id, traccar_device_id) WHERE ((traccar_device_id IS NOT NULL) AND (deleted_at IS NULL))
flota.vehiculo (placa) WHERE (deleted_at IS NULL)
flota.vehiculo_propiedad (vehiculo_id) WHERE (hasta IS NULL)
flota.viaje (vehiculo_id) WHERE (fin_at IS NULL)
incidentes.incidente (org_id, codigo)
incidentes.incidente (org_id, incidente_id)
inventario.bodega (org_id) WHERE ((tipo = 'principal'::text) AND activo)
inventario.bodega (org_id, bodega_id)
inventario.bodega (org_id, codigo)
inventario.bodega (responsable_id) WHERE ((tipo = 'maleta'::text) AND activo)
inventario.categoria (org_id, categoria_id)
inventario.categoria (org_id, nombre)
inventario.compra (org_id, clave_acceso) WHERE ((clave_acceso IS NOT NULL) AND (estado <> 'anulada'::text))
inventario.compra (org_id, compra_id)
inventario.compra (org_id, proveedor_id, numero_factura) WHERE (estado <> 'anulada'::text)
inventario.conteo (bodega_id) WHERE (estado = ANY (ARRAY['abierto'::text, 'contado'::text]))
inventario.conteo (org_id, conteo_id)
inventario.conteo (org_id, numero)
inventario.conteo_detalle (conteo_id, producto_id)
inventario.marca (org_id, marca_id)
inventario.marca (org_id, nombre)
inventario.movimiento (org_id, movimiento_id)
inventario.movimiento (org_id, numero)
inventario.movimiento_detalle (movimiento_id, producto_id)
inventario.producto (org_id, codigo)
inventario.producto (org_id, producto_id)
inventario.proveedor (org_id, proveedor_id)
inventario.proveedor (org_id, ruc)
inventario.proveedor_producto (proveedor_id, codigo_proveedor)
inventario.solicitud_compra_linea (solicitud_id, producto_id)
inventario.stock (producto_id, bodega_id)
ordenes.orden_trabajo (org_id, numero)
ordenes.orden_trabajo (org_id, orden_id)
ordenes.orden_trabajo (vehiculo_id) WHERE (estado = ANY (ARRAY['abierta'::text, 'en_proceso'::text]))
ordenes.ot_detalle (orden_id, producto_id)
registry.organizacion (slug) WHERE (deleted_at IS NULL)
registry.usuario (org_id, usuario_id)
```

## Borrado en cascada (ON DELETE CASCADE)

```text
clientes.comprobante_detalle.comprobante_id → clientes.comprobante
clientes.contacto.cliente_id → clientes.cliente
comercial.factura_detalle.factura_id → comercial.factura_serlogin
comercial.plan_modulo.plan_id → comercial.plan
flota.capacitacion_asistente.cap_id → flota.capacitacion
flota.conductor_documento.conductor_id → flota.conductor
flota.vehiculo_documento.vehiculo_id → flota.vehiculo
incidentes.incidente_evento.incidente_id → incidentes.incidente
incidentes.parte_policial.incidente_id → incidentes.incidente
incidentes.reporte_ecu911.incidente_id → incidentes.incidente
inventario.compra_detalle.compra_id → inventario.compra
inventario.conteo_detalle.conteo_id → inventario.conteo
inventario.movimiento_detalle.movimiento_id → inventario.movimiento
inventario.solicitud_compra_linea.solicitud_id → inventario.solicitud_compra
ordenes.ot_detalle.orden_id → ordenes.orden_trabajo
```

## Triggers (además de set_updated_at)

```text
clientes.cliente | auditar | trg_auditar
clientes.comprobante | auditar | trg_auditar
clientes.comprobante | comprobante_ciclo | trg_comprobante_ciclo
clientes.comprobante | comprobante_secuencial | trg_comprobante_secuencial
clientes.comprobante_detalle | comprobante_detalle_congelado | trg_comprobante_detalle_congelado
clientes.contrato | auditar | trg_auditar
clientes.pago_cliente | auditar | trg_auditar
clientes.pago_cliente | pago_cliente_saldo | trg_comprobante_saldo
clientes.retencion | auditar | trg_auditar
clientes.retencion | retencion_saldo | trg_comprobante_saldo
comercial.factura_serlogin | auditar | trg_auditar
comercial.factura_serlogin | factura_numero | trg_factura_numero
comercial.pago | auditar | trg_auditar
comercial.pago | pago_saldo | trg_pago_saldo
comercial.suscripcion | auditar | trg_auditar
flota.agencia | agencia_en_cooperativa | trg_agencia_en_cooperativa
flota.alerta_rastreo | en_propiedad | trg_en_propiedad
flota.alerta_rastreo | en_propiedad_upd | trg_en_propiedad
flota.asignacion_vehiculo | asignacion_activos | trg_asignacion_activos
flota.asignacion_vehiculo | auditar | trg_auditar
flota.asignacion_vehiculo | en_propiedad | trg_en_propiedad
flota.asignacion_vehiculo | en_propiedad_upd | trg_en_propiedad
flota.conductor | auditar | trg_auditar
flota.conductor_documento | documento_ambito | trg_documento_ambito
flota.integracion_traccar | auditar | trg_auditar
flota.llenado_combustible | en_propiedad | trg_en_propiedad
flota.llenado_combustible | en_propiedad_upd | trg_en_propiedad
flota.llenado_combustible | llenado_km | trg_llenado
flota.mantenimiento_ejecutado | en_propiedad | trg_en_propiedad
flota.mantenimiento_ejecutado | en_propiedad_upd | trg_en_propiedad
flota.mantenimiento_ejecutado | mantenimiento_proximo | trg_mantenimiento
flota.novedad | en_propiedad | trg_en_propiedad
flota.novedad | en_propiedad_upd | trg_en_propiedad
flota.odometro | bloquear_periodo_cerrado | trg_bloquear_periodo_cerrado
flota.odometro | en_propiedad | trg_en_propiedad
flota.odometro | en_propiedad_upd | trg_en_propiedad
flota.odometro | odometro_km | trg_odometro_km
flota.traslado_vehiculo | auditar | trg_auditar
flota.vehiculo | auditar | trg_auditar
flota.vehiculo | baja_evento | trg_vehiculo_baja_evento
flota.vehiculo | org_fijo | trg_vehiculo_org_fijo
flota.vehiculo | propiedad_inicial | trg_vehiculo_propiedad_inicial
flota.vehiculo | vehiculo_km | trg_vehiculo_km
flota.vehiculo_documento | documento_ambito | trg_documento_ambito
flota.vehiculo_evento | en_propiedad | trg_en_propiedad
flota.vehiculo_evento | inmutable | trg_evento_inmutable
flota.viaje | en_propiedad | trg_en_propiedad
flota.viaje | en_propiedad_upd | trg_en_propiedad
flota.viaje | viaje_ciclo | trg_viaje
incidentes.incidente | auditar | trg_auditar
incidentes.incidente | en_propiedad | trg_en_propiedad
incidentes.incidente | en_propiedad_upd | trg_en_propiedad
incidentes.incidente | incidente_coherencia | trg_incidente
incidentes.siniestro | auditar | trg_auditar
incidentes.siniestro | en_propiedad | trg_en_propiedad
incidentes.siniestro | en_propiedad_upd | trg_en_propiedad
inventario.bodega | auditar | trg_auditar
inventario.compra | auditar | trg_auditar
inventario.compra | bloquear_periodo_cerrado | trg_bloquear_periodo_cerrado
inventario.compra | compra_ciclo | trg_compra_ciclo
inventario.compra_detalle | compra_detalle_congelado | trg_compra_detalle_congelado
inventario.conteo | auditar | trg_auditar
inventario.conteo | conteo_cargar | trg_conteo_ciclo
inventario.conteo | conteo_ciclo | trg_conteo_ciclo
inventario.conteo | numerar | trg_numerar
inventario.conteo_detalle | conteo_detalle_ciclo | trg_conteo_detalle
inventario.kardex | kardex_inmutable | trg_kardex_inmutable
inventario.movimiento | auditar | trg_auditar
inventario.movimiento | bloquear_periodo_cerrado | trg_bloquear_periodo_cerrado
inventario.movimiento | movimiento_ciclo | trg_movimiento_ciclo
inventario.movimiento | movimiento_compra | trg_movimiento_compra
inventario.movimiento | movimiento_compra_estado | trg_movimiento_compra_estado
inventario.movimiento | numerar | trg_numerar
inventario.movimiento_detalle | movimiento_detalle_congelado | trg_movimiento_detalle_congelado
inventario.producto | auditar | trg_auditar
ordenes.orden_trabajo | auditar | trg_auditar
ordenes.orden_trabajo | bloquear_periodo_cerrado | trg_bloquear_periodo_cerrado
ordenes.orden_trabajo | en_propiedad | trg_en_propiedad
ordenes.orden_trabajo | en_propiedad_upd | trg_en_propiedad
ordenes.orden_trabajo | numerar | trg_numerar
ordenes.orden_trabajo | ot_ciclo | trg_ot_ciclo
ordenes.orden_trabajo | ot_registra_mantenimiento | trg_ot_registra_mantenimiento
ordenes.ot_detalle | ot_detalle_congelado | trg_ot_detalle_congelado
```
<!-- GENERADO:FIN -->

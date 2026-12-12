# Base de datos de SERLOGIN ERP

Versión 3.3 · PostgreSQL 16 · **dos bases de datos** en el mismo servidor.

| Base | Qué guarda | Definición |
|---|---|---|
| `serlogin_central` | Identidad y permisos, **compartida por varios sistemas** (ERP, GPS, panel de auditoría): organizaciones, usuarios, contraseñas, roles y permisos, aplicaciones OAuth. | [`api-backend/db/central/ddl_central.sql`](../api-backend/db/central/ddl_central.sql) |
| `serlogin_erp` | El negocio del ERP: comercial, clientes, inventario, flota, incidentes, más una réplica mínima de la identidad. | [`api-backend/db/ddl_completo.sql`](../api-backend/db/ddl_completo.sql) |
El mapa visual, con una explicación al hacer clic en cada tabla, está en
[`docs/PLANO_BD.html`](PLANO_BD.html) (se abre con doble clic).

---

## 1. Qué problema resuelve

SERLOGIN presta un servicio de movilización a cooperativas de ahorro y crédito, como la COAC Calceta:
pone motos y vehículos con sus conductores al servicio de las agencias de la cooperativa, los
rastrea por GPS, les da mantenimiento y responde cuando pasa algo (un robo, un choque).

La base de datos guarda todo eso en un solo lugar: quién usa el sistema, a qué cooperativa se le
sirve, qué vehículos y repuestos hay, qué mantenimiento toca, qué alertas llegaron del GPS, qué
incidentes ocurrieron y qué se le cobra a cada quien.

## 2. La idea que lo ordena todo: una organización por inquilino

La base está pensada para varias organizaciones a la vez. SERLOGIN es una; cada cooperativa cliente
es otra. Sirve imaginarlo como un edificio: una sola construcción, pero cada departamento tiene
su llave y no ve lo del vecino.

Esa llave es la columna **`org_id`**. Casi todas las tablas la tienen y apunta a
`registry.organizacion`, la réplica local de la base central. La excepción es SERLOGIN (`organizacion.tipo = 'serlogin'`), que
administra la plataforma y puede ver todo.

Que cada cooperativa vea solo lo suyo lo garantiza la propia base con **RLS** (sección 7), no solo
el backend: aunque una consulta olvide filtrar por `org_id`, PostgreSQL oculta las filas ajenas.

Las tablas "hijas" (líneas de detalle, documentos de un vehículo, eventos de un incidente) no
llevan `org_id` propio: pertenecen a la organización de su tabla padre.

## 3. Por qué dos bases, y cómo se hablan

La identidad (quién eres, qué puedes) la usan varios sistemas de SERLOGIN, no solo el ERP. Por eso
vive en su propia base, `serlogin_central`, y cada sistema tiene la suya para su negocio.

Entre dos bases de PostgreSQL **no puede haber claves foráneas**. Para que el negocio pueda apuntar
a una organización o a un usuario, la base del ERP tiene un esquema **`registry`** con una copia
mínima de ambos (id, nombre, tipo, estado). Los ids son los mismos que en central. Cuando el
backend crea o modifica una organización o un usuario en central, en la misma operación actualiza la
réplica. Es el mismo patrón que `registry.tenant` en ku_identity.

El login lo hace la base central y devuelve `org_id` y `usuario_id`; el ERP los recibe en el token
y con ellos filtra todo.

## 4. Los esquemas

Un esquema es un cajón que agrupa tablas de un mismo tema.

**Base `serlogin_central`:**

| Esquema | Tablas | Qué guarda |
|---|---|---|
| `central` | 13 | Organizaciones, usuarios, contraseñas, dispositivos para push, módulos, acciones, permisos, roles, parámetros globales, bitácora de sesión y auditoría de identidad. |
| `oauth` | 3 | Aplicaciones externas autorizadas a usar la API y sus tokens. |

**Base `serlogin_erp`:**

| Esquema | Tablas | Qué guarda |
|---|---|---|
| `registry` | 2 | Réplica de organizaciones y usuarios de la base central, para claves foráneas y RLS. |
| `comun` | 5 | Infraestructura de todos los módulos: archivos subidos, notificaciones, configuración de alertas, auditoría del negocio y numeración de documentos. |
| `comercial` | 6 | Planes, suscripciones, lo que SERLOGIN factura a cada cooperativa y sus pagos. |
| `clientes` | 8 | La cooperativa como cliente comercial: sus agencias, contactos, contratos y la facturación electrónica del SRI. |
| `inventario` | 20 | Bodegas (principal y maletas de técnicos), repuestos, stock, kardex, compras, movimientos (ingresos, transferencias, egresos, ventas), conteos físicos y órdenes de trabajo del taller. |
| `flota` | 17 | Vehículos, conductores, sus documentos, a qué agencia está asignada cada unidad, geocercas y alertas del GPS, viajes, combustible y reglas de mantenimiento. |
| `incidentes` | 5 | Robos, choques, averías y SOS, con su línea de tiempo, el parte policial, el reporte al ECU 911 y el reclamo al seguro. |

## 5. Cómo se conectan

```
BASE CENTRAL: central.organizacion ─ usuario ─ credencial · roles · permisos · oauth
       │ (el backend replica id, nombre, tipo, estado)
       ▼
registry.organizacion · registry.usuario   (cada tabla del negocio lleva su org_id)
 ├─ comun: archivo · notificacion · configuracion_alerta · audit_log · secuencia
 ├─ comercial.suscripcion ─ plan ─ factura_serlogin ─ pago
 │
 ├─ clientes.cliente  (la cooperativa)
 │    └─ cliente_agencia  (Matriz, Manta, Bahía…)
 │    └─ contrato ─ comprobante (SRI) ─ retencion / pago_cliente
 │
 ├─ inventario.producto · bodega (principal y maletas)
 │    ├─ compra ─ compra_detalle           (la factura del proveedor)
 │    ├─ movimiento ─ movimiento_detalle   (LA ÚNICA PUERTA al stock)
 │    ├─ conteo ─ conteo_detalle           (inventario físico)
 │    └─ kardex ─ stock                    (los escribe solo la base)
 │
 ├─ ordenes.orden_trabajo ─ ot_detalle   (el taller: une un vehículo con los repuestos de una maleta)
 │
 ├─ flota.vehiculo ─ vehiculo_documento
 │    ├─ conductor ─ conductor_documento
 │    ├─ asignacion_vehiculo ─ cliente_agencia   (qué unidad sirve a qué agencia)
 │    ├─ alerta_rastreo ─ geocerca               (lo que manda Traccar)
 │    ├─ viaje · llenado_combustible
 │    └─ regla_mantenimiento ─ mantenimiento_ejecutado ─ ordenes.orden_trabajo
 │
 └─ incidentes.incidente ─ vehiculo, conductor, cliente, agencia
      └─ incidente_evento · parte_policial · reporte_ecu911 · siniestro
```

Los puentes entre esquemas son pocos y son los que cuentan la historia del negocio:

- **ordenes ↔ flota e inventario:** la orden de trabajo es el puente: arma el mantenimiento de un vehículo de flota y consume repuestos de la maleta del técnico en inventario.
- **flota → clientes:** cada vehículo se asigna a una agencia de la cooperativa.
- **incidentes → flota y clientes:** un incidente involucra una unidad, un conductor y una agencia.

## 6. El día a día, tabla por tabla

Así está pensado cada proceso en el modelo. El backend nuevo que lo implementa todavía se está construyendo.

### Primero, los productos
Los repuestos se registran a mano en `inventario.producto` (código, nombre, categoría, marca, unidad
de medida, stock mínimo). Los costos no se escriben: los calcula la base con cada compra.

### La regla de oro: nadie toca el stock directamente
Todo lo que entra o sale de una bodega es un **movimiento** (`inventario.movimiento`) con sus
líneas: ingreso, egreso, transferencia, venta, inventario inicial. Se crea en borrador y se
**confirma**. Al confirmarlo, la base escribe el kardex y el stock en la misma operación, y si no
alcanza lo rechaza con un mensaje claro: *"Stock insuficiente en Maleta de Juan: disponible 3 ·
pedido 5 de FIL Filtro de aceite"*. La aplicación ni siquiera tiene permiso para escribir el
kardex o el stock. Así el inventario **no puede quedar en negativo**, tenga el bug que tenga el
programa.

### Llega una compra de repuestos
1. Se carga la factura del proveedor (el XML, o el número de autorización y el sistema la baja del
   SRI). Queda en `inventario.compra` con sus líneas en `compra_detalle`, tal como vienen en la
   factura. Si el proveedor es nuevo, se crea. La misma factura no se puede cargar dos veces.
2. A cada línea se le asigna nuestro producto. La primera vez a mano; las siguientes facturas del
   mismo proveedor lo reconocen solas gracias a `proveedor_producto`, que también guarda el factor
   de conversión (si vende cajas de 12, el costo se compara por unidad).
3. Se hace el **ingreso a bodega**: un movimiento de tipo ingreso, con la bodega que se elija (puede
   ser más de uno, a distintas bodegas). La base no deja ingresar más de lo facturado, y cuando todo
   entró marca la compra como recibida.
4. Desde ese momento la factura y sus líneas quedan congeladas: son el historial de precios. La
   vista `v_historial_precios` muestra cuánto subió o bajó cada producto respecto a la compra
   anterior, del mismo proveedor y en general.

### Los repuestos van a la maleta del técnico
Cada técnico tiene su propia bodega tipo **maleta**. Para que pueda usar un repuesto, primero hay
que enviárselo con una **transferencia** desde la bodega principal: sale de la principal en el
momento, y queda "por confirmar" hasta que el técnico registra que la recibió. Solo él puede
confirmarla.

### Un vehículo entra al taller
1. Se abre una `ordenes.orden_trabajo` con el vehículo, el técnico, su maleta y el kilometraje.
   El vehículo pasa a estado `taller`. Un vehículo no puede tener dos órdenes abiertas.
2. Se van agregando las líneas en `ot_detalle`: repuestos, servicios o mano de obra.
3. Al **cerrar** la orden (con el kilometraje de cierre) la base descuenta los repuestos de la
   maleta del técnico al costo promedio, escribe ese costo en cada línea, devuelve el vehículo a
   `operativo` y registra en `mantenimiento_ejecutado` qué regla se cumplió y cuándo toca la
   siguiente. Si en la maleta no hay lo que la orden pide, la orden no cierra.
4. Si hay que anular una orden ya cerrada, los repuestos vuelven solos a la maleta.
5. Lo que no se usó vuelve a la principal con otra transferencia.

### Conteo físico
Se abre un `inventario.conteo` sobre una bodega: la base copia lo que dice el sistema y **bloquea
la bodega** (nada se mueve mientras se cuenta). Se registra lo contado; cada diferencia debe
explicarse. Lo aprueba una persona distinta de la que contó, y al aprobarlo la base genera el
ajuste. Todo queda en el kardex y en la auditoría.

### Se asigna una moto a una agencia
Se inserta una fila en `flota.asignacion_vehiculo` con vehículo, agencia y conductor. Para cambiarla
no se borra: se le pone `fecha_fin` a la actual y se crea otra. La base impide que un vehículo
tenga dos asignaciones abiertas a la vez.

### Llega una alerta del GPS
El GPS no se administra aquí: vive en **Traccar**. Un proceso consulta Traccar y guarda en
`flota.alerta_rastreo` los eventos (salida de geocerca, exceso de velocidad, SOS), con la hora en
que ocurrieron según Traccar. Si el mismo evento llega dos veces, la base lo rechaza. Como cada
organización tiene su propio servidor Traccar, esa comprobación se hace dentro de cada
organización. La última posición conocida queda copiada en el
propio `flota.vehiculo`; el historial completo se consulta en Traccar.

### Roban una moto
1. Se abre un `incidentes.incidente` con vehículo, conductor, cooperativa y agencia. El código (INC-2026-0001) lo asigna la base.
2. Cada paso (llamada a la agencia, aviso a la policía, bloqueo) se anota en `incidente_evento` con su hora.
3. Cuando llegan, se registran el `parte_policial` y el `reporte_ecu911`.
4. Si hay reclamo al seguro, se abre un `siniestro`.

### Se sube la matrícula escaneada de un vehículo
1. Los datos del documento (tipo, número, vencimiento) van en `flota.vehiculo_documento`.
2. El archivo escaneado va en `central.archivo`, con `entidad = 'vehiculo_documento'` y el id del documento.
   Si tiene varias páginas, son varias filas en `archivo`. Con los documentos del conductor es igual, usando `conductor_documento`.

### SERLOGIN le cobra a la cooperativa
La cooperativa tiene una `central.suscripcion` a un plan. SERLOGIN emite la `central.factura_serlogin`
y cada abono se registra en `central.pago` (puede pagarse por partes).

### La cooperativa factura a sus clientes (SRI)
Es otro circuito, en `clientes`: `comprobante` con los datos que exige el SRI, sus líneas en
`comprobante_detalle`, las `retencion` que aplica el cliente y los `pago_cliente`.

## 7. Decisiones de diseño que conviene saber explicar

**El kardex no se edita ni se borra.** Es un libro contable. Si hubo un error, se corrige con un
movimiento de ajuste, igual que en contabilidad. La base lo impide con un trigger.

**El GPS vive en Traccar.** Guardar cada posición de cada vehículo llenaría la base de millones de
filas que Traccar ya guarda. Aquí solo queda el enlace al dispositivo y la última posición.

**Un solo lugar para los archivos.** En vez de una columna de URL en cada tabla, todos los archivos
van en `central.archivo`. Así se sabe quién subió qué, cuánto pesa y de qué tipo es, y un documento
puede tener varias páginas.

**Los números los da la base.** Órdenes, movimientos, incidentes, facturas y secuenciales del SRI se
numeran con `central.secuencia` en la misma transacción: dos personas no reciben nunca el mismo
número y no quedan saltos, que es lo que exige el SRI.

**Lo que ya pasó no se edita.** Una compra ingresada, una orden cerrada, un comprobante emitido al
SRI: quedan congelados. Si hubo un error, se anula y se hace otro; la base lo impide con triggers.

**Los kilómetros solo avanzan.** Órdenes, viajes y tanqueadas validan que el kilometraje no sea menor
que el último y actualizan el del vehículo. Un cambio de odómetro se declara aparte.

**Las cosas se cierran, no se borran.** Asignaciones, suscripciones y transferencias guardan su historial
cerrando con una fecha o un estado. Solo cuatro tablas tienen borrado lógico (`deleted_at`):
organización, usuario, cliente y vehículo. Al dar de baja uno de ellos se libera su valor único:
si un vehículo se da de baja, su placa se puede volver a registrar.

**Los secretos nunca se guardan en claro.** Las contraseñas se guardan como hash, que sirve para
comparar pero no para recuperar el valor. El token de Traccar es distinto: el sistema lo necesita
para conectarse, así que se guarda **cifrado**, y la clave para descifrarlo está en el backend, no
en la base.

**Los estados son texto con una lista cerrada.** Por ejemplo, `vehiculo.estado` solo acepta
`operativo`, `taller` o `baja`. Si se intenta guardar otra cosa, la base lo rechaza.

**Algunos totales los calcula la base.** Los subtotales de las líneas, el costo por unidad de cada
compra, el rendimiento de combustible y el estado de pago de las facturas son columnas generadas o
las mantiene un trigger: nadie las escribe, así que no pueden quedar desajustadas.

**Cada regla tiene nombre.** Cuando la base rechaza algo dice por qué (`ck_stock_no_negativo`,
`ex_asignacion_vehiculo_solape`), y así la pantalla puede mostrar un mensaje entendible.

## 8. Cómo se mantiene la integridad

La integridad es que los datos no puedan quedar contradictorios o imposibles: stock negativo, una
moto asignada a dos agencias a la vez, una alerta repetida. Se protege en cuatro capas, de la más
dura a la más blanda:

**1. Reglas dentro de la base.** Son la última defensa: se cumplen aunque el backend tenga un bug o
alguien escriba SQL a mano.

| Regla | Qué impide | Ejemplo |
|---|---|---|
| Clave primaria | filas duplicadas | dos vehículos con el mismo id |
| Clave foránea | apuntar a algo que no existe | una asignación a un vehículo borrado |
| Único | valores repetidos | dos vehículos activos con la misma placa |
| CHECK | valores imposibles | stock negativo, un estado que no está en la lista |
| NOT NULL | datos obligatorios vacíos | una alerta sin hora del evento |
| Trigger | operaciones prohibidas | editar una línea del kardex |

**2. Procesos dentro de la base.** Las operaciones que tocan varias tablas (confirmar un movimiento,
cerrar una orden, aprobar un conteo, registrar un pago) las ejecuta la propia base con triggers, en
una sola transacción: o se hace todo, o no se hace nada. Bloquea la fila de stock mientras la
modifica, así dos técnicos no descuentan el mismo repuesto a la vez. El backend solo crea el
documento y lo confirma.

**3. Seguridad por organización (RLS).** Ver la sección 9.

**4. Pruebas automáticas.** [`api-backend/db/pruebas/integridad.sql`](../api-backend/db/pruebas/integridad.sql)
intenta hacer cosas prohibidas (stock negativo, placa repetida, editar el kardex) y comprueba que la
base las rechace. Se corre con `npm run db:probar` y no deja datos. **Cada vez que se cambia la
estructura, se agrega el caso que lo demuestra**: así una regla no se pierde sin que nadie lo note,
que fue lo que pasó con el stock no negativo al pasar de la v1 a la v2.

## 9. RLS: que cada cooperativa vea solo lo suyo

**Qué es.** *Row Level Security* (seguridad a nivel de fila) es una función de PostgreSQL: a cada
tabla se le ponen reglas que dicen qué filas puede ver o modificar quien consulta. La base las aplica
en **todas** las consultas, las escriba quien las escriba.

**Por qué importa en este sistema.** Aquí conviven varias cooperativas en la misma base. Sin RLS, la
separación depende de que cada consulta del backend lleve `WHERE org_id = …`. Basta **una** consulta
olvidada, en un reporte o un endpoint nuevo, para que la Cooperativa A vea los vehículos, incidentes o
facturas de la Cooperativa B. Son datos de seguridad (rutas, robos) y datos financieros. Con RLS ese
olvido ya no filtra nada: la base oculta las filas ajenas de todas formas.

**Cómo funciona aquí** ([`api-backend/db/rls.sql`](../api-backend/db/rls.sql)):

1. El backend se conecta a las dos bases con el usuario `serlogin_app`, no con `postgres`. El superusuario se salta
   RLS siempre, así que conectarse con él la anula por completo.
2. Al iniciar cada operación, el backend le dice a la base de qué organización es el usuario:
   `set_config('app.org_id', …)`. Ese dato sale del token de login, no de lo que mande el navegador.
3. Si el backend olvida decirlo, no se ve **nada**. Falla cerrado, no abierto.
4. SERLOGIN ve todo, y eso lo decide la base mirando `organizacion.tipo`, no un parámetro que se pueda falsificar.

**Qué reglas hay:**

| Tablas | La cooperativa puede… |
|---|---|
| Vehículos, conductores, inventario, incidentes, clientes, usuarios | ver y modificar lo suyo, sin crear ni mover nada hacia otra cooperativa |
| Documentos, líneas de detalle, eventos (tablas "hijas") | lo mismo que con su tabla padre: si no ve el vehículo, tampoco ve sus documentos |
| Su réplica de organización y usuarios, la suscripción, las facturas y los pagos de SERLOGIN | **solo ver**. Así no puede cambiarse a tipo "serlogin" ni marcar sus facturas como pagadas |
| Catálogos (tipos de vehículo, planes, módulos) | solo ver. Los administra SERLOGIN |
| Roles y parámetros | ver los globales y los suyos, y modificar solo los suyos |
| Kardex y auditoría | agregar, nunca editar ni borrar |

**Lo que RLS no cubre, lo cubren las claves compuestas.** Cuando la base comprueba una clave
foránea, ignora RLS. Por eso toda relación entre tablas de una organización exige que el `org_id`
del hijo coincida con el del padre: una cooperativa no puede asignar un vehículo propio a una agencia
ajena ni aunque conozca su id.

Las pruebas de `npm run db:probar` (base central + base de negocio) verifican todo esto: el flujo completo del inventario
con la maleta, los kilómetros, los pagos, y RLS actuando como la Cooperativa A e intentando ver y
modificar datos de la Cooperativa B.

## 10. Lo que la base todavía no resuelve

Es importante saberlo para no prometer lo que no hay:

- **El backend actual no está adaptado a esta base.** Se conecta como `postgres` a una sola base, no declara la organización ni el usuario, y escribe el stock directo. Hay que reescribirlo: dos conexiones (central para login e identidad, erp para el negocio), rol `serlogin_app`, sincronización de `registry` y movimientos de inventario.
- **La réplica `registry` depende del backend.** Si se crea un usuario en central y no se replica, el ERP no lo conoce. Conviene un job que compare ambas bases y avise.
- **El XML firmado y el RIDE del comprobante** siguen como URL en la propia tabla: son archivos que genera el SRI, no escaneos.
- **RRHH está anclado pero no construido:** `usuario.empleado_id` y `conductor.empleado_id` existen, pero sin tabla a la cual apuntar.
- **El código del backend todavía tiene restos de Prisma** aunque la base ya no lo usa.

## 11. Cómo levantar la base en tu máquina

```bash
cd api-backend
cp .env.example .env          # definir POSTGRES_PASSWORD
docker compose up -d          # crea el contenedor serlogin_db con las DOS bases y carga sus DDL y RLS
```

Queda en `localhost:5432`, bases `serlogin_central` y `serlogin_erp`, con dos usuarios:

| Usuario | Clave | Para qué |
|---|---|---|
| `postgres` | la de `POSTGRES_PASSWORD` en `.env` | administrar: cambiar la estructura, cargar datos, correr pruebas. Se salta RLS. |
| `serlogin_app` | la que fija `rls.sql` (solo local) | lo que debe usar el backend. Respeta RLS. |

Los scripts solo se cargan la **primera vez** que se crea el volumen. Si cambias cualquier DDL o RLS y
quieres empezar de cero (esto **borra los datos**):

```bash
docker compose down -v && docker compose up -d
```

Después de cambiar la base:

```bash
npm run db:probar   # comprueba que las reglas de integridad se cumplen
npm run plano       # regenera el plano y la referencia de docs/CONTEXTO_BD_IA.md
```

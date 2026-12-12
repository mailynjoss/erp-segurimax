# Plan: sacar las órdenes de trabajo y hacerlas aparte

Contexto: se empieza por el esquema `flota`. Las órdenes se separan en su propio dominio y se construyen después, sin bloquear flota.

## 1. Cómo están hoy (verificado en `ddl_completo.sql` v3.1)

Las órdenes viven dentro de `inventario` y están pegadas a otros dos dominios por triggers:

| Pieza | Dónde está | Con qué se acopla |
|---|---|---|
| `inventario.orden_trabajo` | `inventario` | técnico (`registry.usuario`), maleta (`inventario.bodega`), vehículo y tipo de servicio (`flota`) |
| `inventario.ot_detalle` | `inventario` | `inventario.producto` (repuestos), `ON DELETE CASCADE` a la orden |
| `inventario.trg_ot_ciclo` | trigger en la orden | **al abrir:** pone el vehículo en `taller` y le sube el km. **Al cerrar:** crea el `movimiento` de stock, congela el costo de los repuestos y deja el vehículo `operativo`. **Al anular:** anula el movimiento |
| `flota.trg_ot_registra_mantenimiento` | trigger en la orden | al cerrar, inserta en `flota.mantenimiento_ejecutado` |
| `inventario.bloquear_periodo_cerrado`, `trg_numerar`, `trg_ot_detalle_congelado` | triggers en la orden | cierre de mes, numeración OT-AAAA-NNNNN, detalle inmutable tras cerrar |
| Referencias entrantes | `flota.mantenimiento_ejecutado.orden_id`, `flota.novedad.orden_cierre_id`, `inventario.movimiento.orden_id`, chequeo de baja en `flota.trg_vehiculo_km` | |

Conclusión: **la orden es el punto de unión entre flota y inventario.** Por eso conviene que sea su propio dominio y no parte de ninguno de los dos.

## 2. Objetivo

- Esquema propio `ordenes` (`ordenes.orden_trabajo`, `ordenes.ot_detalle`) y módulo Java propio `com.serlogin.api.ordenes` con las tres capas hexagonales (`domain`, `application`, `infrastructure`).
- Flota y inventario dejan de contener lógica de órdenes; se hablan con ellas por **contratos claros**, no por tablas ajenas.

## 3. Contratos entre dominios (puertos)

Lo que `ordenes` necesita de otros, definido como interfaces en `application/`:

| Puerto | Lo implementa | Para qué |
|---|---|---|
| `VehiculoPort` | flota | consultar vehículo (¿baja? ¿km actual?), marcar `taller` / `operativo`, actualizar km |
| `StockPort` | inventario | consumir repuestos de la maleta del técnico al cerrar y devolver costos; anular el consumo |
| `MantenimientoPort` | flota | registrar `mantenimiento_ejecutado` al cerrar |
| `TecnicoPort` | usuarios | validar técnico y su maleta |

Y lo que otros necesitan de `ordenes`: solo el `orden_id` (flota guarda `orden_id` y `orden_cierre_id` como referencia, sin lógica de la orden).

## 4. Qué hacer con los triggers (decisión de fondo)

El DDL v3.1 confía las reglas críticas a la base ("la base lo mantiene"). **Recomendación:** no reescribirlas en Java de golpe.

- **Etapa A (separar sin cambiar el comportamiento):** mover las tablas a `ordenes` con una migración nueva (`ALTER TABLE ... SET SCHEMA`) y recrear las funciones que citan `inventario.orden_trabajo` por nombre. Los triggers siguen siendo la red de seguridad. Java solo orquesta y llama.
- **Etapa B (opcional, después):** mover la orquestación a casos de uso Java dentro de una sola transacción `@Transactional`, dejando los triggers como validación de última línea. Se hace solo si hace falta testearlo sin base.

Así no se duplica la regla en dos sitios y no se rompe lo que ya está diseñado.

## 5. Reglas de dominio de la orden (cada una con prueba)

1. Estados: `abierta → en_proceso → cerrada | anulada`. Una orden `anulada` no cambia más.
2. Una orden **no se borra**: se anula.
3. Cerrada, es inmutable; lo único posible es anularla.
4. No se puede abrir sobre un vehículo dado de baja.
5. `km_apertura` ≥ km actual del vehículo; `km_cierre` ≥ `km_apertura`; cerrar exige `km_cierre`.
6. Los repuestos salen de una **maleta** (no de la bodega) y la maleta es del técnico de la orden.
7. No se cambia vehículo, técnico ni maleta de una orden: se anula y se abre otra.
8. El costo de los repuestos lo fija la base al cerrar, no el cliente.
9. Un vehículo con orden abierta no puede darse de baja.

## 6. Las órdenes históricas del panel provisional (cuidado)

`CONTROL DE ORDENES` tiene órdenes reales hasta la 782. **No se cargan "como cerradas" por el camino normal**: el trigger de cierre crearía movimientos de stock, cambiaría el estado y el km del vehículo y alteraría el inventario.

- La carga histórica usa una vía propia (bandera de sesión como `inventario.interno`, o tabla `ordenes.orden_historica`) que **no consume stock ni toca el vehículo**. Respeta la regla de la responsable: egresos solo cuando ella lo ordena.
- Brechas ya conocidas: el ERP exige técnico (usuario), maleta y tipo de servicio, y el técnico histórico es un proveedor externo. Se resuelve con el campo `tecnico_externo` y un técnico genérico "Proveedor externo".
- Se hace **después** de flota, con el cargador de `docs/GUIA_INTEGRACION_ORDENES_FLOTA.md`.

## 7. Fases

| Fase | Entregable | Listo cuando |
|---|---|---|
| 0 (ahora) | Flota primero. Las columnas `orden_id` de flota ya son opcionales: flota no depende de órdenes | Flota funciona sin órdenes |
| 1 ✅ | Migración `011_ordenes_schema.sql`: tablas a `ordenes`, funciones recreadas, RLS y GRANTs. **Hecha en la rama `feat/esquema-ordenes`** (DDL 3.2) | `integridad.sql` pasa igual que antes: 112/112 en PGlite, con DDL nuevo y con 3.1 + migración. Falta repetirlo en PostgreSQL 16 real |
| 2 | Módulo Java `ordenes`: dominio + casos de uso (abrir, cerrar, anular) con repositorio en memoria y puertos | Pruebas de las 9 reglas pasan sin base |
| 3 | Adaptadores JDBC y REST de `ordenes`; adaptadores de `VehiculoPort`, `StockPort`, `MantenimientoPort` | Abrir/cerrar una orden funciona contra BD de desarrollo |
| 4 | Carga histórica por la vía propia (§6) | 782 órdenes cargadas sin mover stock |
| 5 | Pantallas de órdenes en el frontend, y retiro del panel provisional para órdenes | Corte verificado |

## 8. Cómo se reparte el trabajo

Mismo método que flota: rama por dominio, `main` solo del responsable. Las fases 2 y 3 son buenas para el pasante con **datos sintéticos** y un repo propio (`ordenes-api`) con el mismo stack Java. Las fases 1 y 4 (migración y datos reales) las haces tú.

## 9. Decisiones que faltan

1. **¿Repo propio `ordenes-api` para el pasante o rama dentro de `flota-api`?** Recomiendo repo propio: es otro dominio con otras dependencias.
2. **¿Se mantienen los triggers (Etapa A) o se pasa la orquestación a Java (Etapa B)?** Recomiendo A primero.
3. **¿Cuándo se hace la carga histórica?** Recomiendo tras terminar flota.

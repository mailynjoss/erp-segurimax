# Historial de versiones de la base `serlogin_erp`

La versión vigente es la **3.3**. Cada cambio de esquema tiene su migración en `database/erp/migrations/`.

| Versión | Qué cambió |
|---|---|
| **3.3** (24 al 27/11/2026) | Flota con cooperativas, agencias y traslado de motos entre organizaciones. Migraciones `012` a `016`. |
| **3.2** | Esquema `ordenes`: `orden_trabajo` y `ot_detalle` salen de `inventario`. Migración `011`. |
| **3.1** | Gestión mensual de flota e inventario: odómetro, novedades, parámetros, informes y cierre de mes. |
| **3.0** | Separación en dos bases: `serlogin_central` (identidad) y `serlogin_erp` (negocio). |
| **2.4** | Claves foráneas compuestas `(org_id, id)`: la base impide relacionar datos de dos organizaciones. |
| **2.3** | Inventario con una sola puerta al stock (`inventario.movimiento`) y correcciones de la revisión del 15/09/2026. |
| 2.2 y anteriores | Compras desde XML y precios (2.2), integridad y RLS (2.1), esquemas `clientes` e `incidentes` y Traccar como fuente del rastreo (2.0). |

## 3.3 en detalle

- `vehiculo.estado` suma `no_operativa`, y la placa es única en todo el sistema.
- `flota.agencia`: las agencias cuelgan de la cooperativa (`org_id`).
- **Cooperativa** es una organización de tipo `cliente` (`registry.v_cooperativa`). Las agencias solo se crean en una cooperativa.
- **Traslado de motos:** `flota.trasladar_vehiculo()` lo ejecuta solo SERLOGIN. Cierra la asignación, cambia la dueña y guarda el traslado y su evento.
- **Historia de la moto:** `vehiculo_org`, `vehiculo_propiedad` y las vistas `v_historial_tecnico_vehiculo` y `v_vehiculo_anterior`.
- **Bitácora:** `vehiculo_evento` solo admite altas. La baja de una moto escribe su evento `baja` con un trigger.
- `novedad` exige `vehiculo_id`, y su urgencia es `emergencia` o `rutina`.
- **Placa y tipo normalizados (migración `016`, 12/12/2026):** la placa se guarda sin guiones ni espacios y en mayúscula (`AAA001`), y el código del tipo de vehículo en minúscula (`moto`). Dos restricciones lo exigen: `ck_vehiculo_placa` y `ck_tipo_vehiculo_codigo`.
- **Roles de central (`V010`, 12/12/2026):** permisos nuevos de `flota.cooperativas`, `flota.agencias` y `flota.traslados`, y los roles globales **Solo lectura** (6 permisos) y **Editor** (12). Probada: sobre una base con datos, su reversa `U010` y una base nueva con el seed quedan iguales.

## 3.2 en detalle

- Funciones `ordenes.trg_ot_ciclo` y `ordenes.trg_ot_detalle_congelado`.
- Las claves foráneas hacia `flota` e `inventario` se mantienen.

## 3.1 en detalle

- Tablas nuevas: `comun.parametro`, `comun.informe`, `comun.cierre_mes`, `flota.odometro`, `flota.novedad`, `flota.modelo_lubricante`.
- Vistas nuevas: `flota.v_estado_aceite` y `flota.v_tendencia_llantas`.
- El odómetro actualiza `km_actuales` y marca los retrocesos; un mes cerrado bloquea la escritura retroactiva.
- Auditoría del 20/10/2026: las tablas nuevas entran a RLS y a las claves compuestas, y el aceite se asigna por modelo.
- Decisión del 20/10/2026: una orden consume solo de la maleta del técnico, y si no alcanza, se rechaza el cierre.

## 3.0 en detalle

- `registry` guarda la réplica mínima de organización y usuario, para claves foráneas y RLS.
- `comun`: archivo, notificación, alertas, auditoría y secuencia.
- `comercial`: plan, suscripción, factura y pago.
- `comercial.plan_modulo` guarda el código del módulo; lo valida el backend.

## 2.4 y 2.3 en detalle

- Cada relación entre tablas con `org_id` usa una clave compuesta, porque RLS no cubre la comprobación de una clave foránea.
- Bodegas con tipo (`principal`, `maleta`, `otra`); cada técnico tiene su maleta.
- Transferencia: egreso en el origen e ingreso en el destino; si el destino es una maleta, el técnico confirma que la recibió.
- Conteo físico: bloquea la bodega, exige observación en las diferencias y lo aprueba otra persona.
- Comprobante electrónico congelado desde que se emite, con IVA por línea (0, 5 y 15 %).
- Auditoría automática en las tablas sensibles y restricciones con nombre (`ck_`, `uq_`, `ex_`) para traducir errores.

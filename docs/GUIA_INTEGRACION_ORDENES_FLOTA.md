# Guía: integrar CONTROL DE ÓRDENES con el esquema FLOTA

Alcance de esta primera etapa: **solo el esquema `flota`**. Inventario, compras, kardex y el módulo de órdenes (`inventario.orden_trabajo`) quedan para después; aquí solo se dejan listos los puntos de enganche.

**Qué es cada carpeta**
- `SISTEMA INVENTARIO` = el ERP. Todo el backend del ERP vive y sigue aquí (`api-backend/`, DDL v3.1).
- `CONTROL DE ORDENES` = el **panel provisional**. Hoy es quien lleva el día a día (órdenes, aceite, novedades, stock) y es la **fuente de datos** para el ERP. No es el sistema final y no se le añade backend propio: se queda como está hasta que el ERP lo reemplace.

Fuente: `C:\Users\segur\tics-developer-code-segurimax\CONTROL DE ORDENES` (datos reales de SERLOGIN: 32 motocicletas, 10 agencias, órdenes hasta la 782).
Destino: esquema `flota` del ERP (DDL v3.1, `api-backend/db/ddl_completo.sql`).

## 1. Dos esquemas que dicen lo mismo (hay que elegir uno)

El panel provisional ya tiene su propio diseño de BD (`codigo/db/migraciones/V1..V3`, Flyway, **escritas pero nunca ejecutadas**) con sus propias tablas `flota.moto`, `flota.agencia`, `flota.persona`, `ordenes.orden_trabajo`. Choca con el `flota` del ERP.

**Decisión:** el esquema oficial es el del ERP (v3.1). Las migraciones V1–V3 del panel provisional no se ejecutan y quedan solo como referencia de lo que el panel necesita. Así no se mantienen dos modelos ni se migra dos veces. Lo mismo vale para su plan de panel Angular + Spring: es del provisional y no define la tecnología del ERP.

## 2. Equivalencias (origen → ERP)

| CONTROL DE ÓRDENES | ERP `flota` | Encaja |
|---|---|---|
| `flota.moto` (placa PK) / `datos_csv/flota.csv` | `flota.vehiculo` (`placa`, `modelo`, tipo = moto) | Sí |
| `flota.agencia` (10) / `agencias.csv` | `clientes.cliente_agencia` (vía `asignacion_vehiculo.cliente_agencia_id`) | Sí, falta el cliente (COAC Calceta) |
| `flota.persona` (conductores) | `flota.conductor` | **Parcial**: el ERP exige cédula |
| `moto_asignacion` (desde/hasta) | `flota.asignacion_vehiculo` (`fecha_inicio`/`fecha_fin`) | **Parcial** (ver §3) |
| `moto_estado_historial` (ACTIVA, EN_TALLER, NO_OPERATIVA, EXCLUIDA) | `vehiculo.estado` (operativo/taller/baja) | **No**: el ERP no guarda historial de estados |
| `reemplazo` (KC787D reemplaza a KC801D) | no existe | **No** |
| `odometros.csv` (GPS, manual, orden) | `flota.odometro` (`fuente` gps/orden/manual, `incoherente`) | Sí, encaja bien |
| `novedades.csv` (NOV-0001…) | `flota.novedad` | Sí, con mapeo de urgencia |
| Ciclo de aceite 3.000 km / 90 días | `flota.regla_mantenimiento` + `comun.parametro` (`ciclo_km`, `ciclo_dias`) | Sí |
| Aceite por modelo (XTZ → Ipone Katana, XC115B → Motul Scooter) | `flota.modelo_lubricante` | Sí, pero necesita `inventario.producto` |
| Órdenes (`ordenes.csv`, `datos/fuentes`) | `inventario.orden_trabajo` y `flota.mantenimiento_ejecutado.orden_id` | **Etapa 2** |
| Regla de llantas ≤4 mm / ≤2 mm | vista `flota.v_tendencia_llantas` (lee mm de las OT) | Etapa 2 |

## 3. Brechas que bloquean la carga (necesitan tu decisión)

1. **Cédula del conductor.** El ERP exige `cedula` de 10 dígitos, única por organización. Los datos de órdenes solo traen nombres. Opciones: (a) tú entregas las cédulas; (b) se permite `cedula` vacía para la carga inicial (cambio al DDL).
2. **Fecha de inicio desconocida.** En órdenes, `desde` puede estar vacío ("fecha desconocida"). `asignacion_vehiculo.fecha_inicio` es obligatoria. Opción: usar una fecha de corte documentada (p. ej. 2026-01-01) y marcarla en la observación.
3. **Fin de asignación.** En órdenes `hasta` es **exclusivo**; en el ERP `fecha_fin` es **inclusivo** (`daterange '[]'`). Hay que restar un día al convertir.
4. **Historial de estados.** El ERP solo tiene el estado actual. Se pierde cuándo una moto estuvo EXCLUIDA o NO_OPERATIVA. Propuesta: mapear EN_TALLER → `taller`; vendidas/bajas → `baja` con `deleted_at`; el historial detallado se conserva en una tabla de apoyo fuera de `flota`, no se pierde.
5. **Reemplazos.** KC787D y KC949D reemplazan temporalmente a KC801D y KC786D. El ERP no tiene dónde guardarlo. Propuesta: modelarlo como dos asignaciones sucesivas y dejar la nota en `motivo_cambio`.
6. **Identificadores de origen.** `flota.novedad` y `mantenimiento_ejecutado` no guardan el id de origen (NOV-0001, orden 000000754). Sin él, la carga no puede ser repetible sin duplicar. Propuesta: tabla de apoyo `flota_staging.origen_id` (tabla, id de origen, id destino).
7. **Urgencia.** Origen usa RUTINA/EMERGENCIA; el ERP, baja/normal/alta/critica. Mapeo propuesto: RUTINA → normal, EMERGENCIA → critica.

Mientras no se decida, **no se modifica el DDL v3.1**.

## 4. Carga automatizada (solo flota)

El insumo ya está limpio: `datos_csv/` se regenera con `codigo/generar_datos_csv.py` y es la entrada del cargador. No se usan los Excel ni los PDF.

Orden de carga (respeta las llaves foráneas), todo en una transacción y repetible:

```
1. organización (SERLOGIN)  → cliente COAC Calceta → 10 agencias
2. catálogos: tipo_vehiculo (moto), tipo_documento, tipo_servicio (aceite…)
3. vehiculo        ← flota.csv        (clave: placa)
4. conductor       ← flota.csv        (clave: cédula; ver brecha 1)
5. asignacion      ← flota.csv        (sin solapes; ver brechas 2 y 3)
6. odometro        ← odometros.csv    (clave: vehiculo + fecha + fuente)
7. novedad         ← novedades.csv    (clave: id de origen, brecha 6)
8. regla_mantenimiento + modelo_lubricante ← config.py (ciclo 3.000/90, grupos)
```

Cada corrida: valida (placas con formato, duplicados, km que retroceden), escribe un reporte y manda las filas malas a un archivo de rechazos sin frenar el resto. Modo `--dry-run` primero.

**Dónde vive el cargador:** en el repo del backend (`segurimax-erp`), nunca en `flota-api`. Estos datos son reales (placas, conductores) y el pasante no debe verlos. El pasante trabaja con datos sintéticos.

## 4b. Convivencia con el panel provisional (transición)

Mientras el ERP no lo reemplace, el panel provisional sigue siendo quien se actualiza a diario y el ERP **recibe** sus datos:

1. El panel provisional sigue como hoy; nadie captura datos nuevos en dos sitios.
2. El cargador es repetible: se puede correr de nuevo sobre `datos_csv/` regenerado y solo agrega o actualiza, sin duplicar.
3. **Corte (cutover):** cuando el ERP cubra flota, se hace una última carga, se verifica contra el panel (unidades, km por moto, novedades abiertas) y desde ese día la captura pasa al ERP. El panel provisional queda de solo lectura como respaldo histórico.
4. Hasta el corte, **la verdad es el panel provisional**; si hay diferencia, gana él.

## 5. Cómo se engancha con las órdenes en la etapa 2

Para no rehacer nada después, la etapa 1 deja listos tres enganches:

- `flota.mantenimiento_ejecutado.orden_id` → se carga en blanco y se llena cuando exista `inventario.orden_trabajo`. El número de orden del proveedor (`000000754`) queda guardado en la tabla de apoyo de la brecha 6.
- `flota.novedad.orden_cierre_id` → igual: las novedades cerradas por una orden se enlazan después.
- `flota.odometro` con `fuente = 'orden'` → las lecturas que hoy vienen de órdenes ya quedan cargadas como odómetro.

Obstáculo conocido de la etapa 2: `inventario.orden_trabajo` exige técnico (`registry.usuario`), maleta de repuestos y tipo de servicio, y el técnico de CONTROL DE ÓRDENES es un **proveedor externo** sin usuario en el sistema. Se resolverá con el campo `tecnico_externo` del ERP y un usuario genérico del proveedor.

## 6. Reglas de CONTROL DE ÓRDENES que el cargador respeta

- No toca inventario: egresos e ingresos solo cuando la responsable lo ordena.
- Nunca borra archivos de CONTROL DE ÓRDENES (la carpeta está sincronizada y ya se perdió contenido una vez). El cargador **solo lee**.
- No lee ni copia `Creenciales panel serlogin.txt`.
- Las cifras salen del pipeline; el cargador no transcribe nada a mano.
- Trampas conocidas de los datos: duplicados del proveedor (una orden por placa y fecha), odómetros incoherentes de KC720D y KC746D (se cargan marcados `incoherente`, no se corrigen).

## 7. Pasos concretos

1. Decidir las brechas 1, 2 y 4 (son las que cambian el resultado).
2. Reconciliar la flota: los datos de órdenes tienen 32 motos activas y Traccar tiene 33 dispositivos; cruzar por placa antes de cargar.
3. Escribir el cargador con `--dry-run` y revisar el reporte con la responsable.
4. Cargar en la BD de desarrollo, nunca directo a producción.
5. Verificar contra el panel actual (cantidad de unidades, última lectura de km por moto).
6. Recién entonces abrir la etapa 2 (órdenes e inventario).

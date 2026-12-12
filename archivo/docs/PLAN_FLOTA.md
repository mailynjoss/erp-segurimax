# Plan del esquema FLOTA (SERLOGIN ERP)

Objetivo: tener un esquema `flota` claro, conectado al panel, y cargar automáticamente los datos que ya existen (Traccar / CSV) sin trabajo manual repetido.

## 1. Qué es FLOTA (en una frase)

Todo lo que responde: **¿qué unidades tenemos, quién las conduce, dónde sirven, en qué estado están y cuándo les toca mantenimiento?**

## 2. Mapa del esquema (5 bloques)

```
CATÁLOGOS            NÚCLEO                 OPERACIÓN DIARIA        MANTENIMIENTO         RASTREO (Traccar)
tipo_vehiculo   →    vehiculo          ←    odometro                regla_mantenimiento   integracion_traccar
tipo_documento       conductor              llenado_combustible     mantenimiento_ejecutado geocerca
tipo_servicio        asignacion_vehiculo    viaje                   novedad               alerta_rastreo
                     vehiculo_documento     capacitacion(+asistente)
                     conductor_documento
```

| Bloque | Tablas | Para qué sirve |
|---|---|---|
| Catálogos | `tipo_vehiculo`, `tipo_documento`, `tipo_servicio` | Listas cerradas: todos escriben igual (moto, SOAT, cambio de aceite). |
| Núcleo | `vehiculo`, `conductor`, `asignacion_vehiculo`, `*_documento` | Quién es quién y dónde está asignado. La asignación **nunca se borra**: se cierra con `fecha_fin`. |
| Operación | `odometro`, `llenado_combustible`, `viaje`, `capacitacion` | Lo que pasa día a día. |
| Mantenimiento | `regla_mantenimiento`, `mantenimiento_ejecutado`, `novedad` | Cada cuántos km toca servicio, qué se hizo, qué falla se reportó. |
| Rastreo | `integracion_traccar`, `geocerca`, `alerta_rastreo` | Traccar es la fuente de verdad del GPS; aquí solo guardamos el enlace y las alertas. |

Reglas clave (ya en el DDL v3.1): km nunca retrocede; una moto o un conductor no pueden estar en dos asignaciones a la vez; vigente/por vencer/vencido de los documentos se calcula en la vista `v_documento_estado`; todo con `org_id` + RLS.

## 3. Problema detectado: hay dos versiones del esquema

- `db/migrations/004_flota.sql` → versión **simple** (vehiculo, agencia, asignacion_moto; estados ACTIVA/MANTENIMIENTO/…).
- `db/ddl_completo.sql` v3.1 → versión **completa** (la de este plan; estados operativo/taller/baja).

**Decisión propuesta:** la v3.1 es la oficial. La migración 004 se reemplaza por una nueva `004_flota_v3.sql` generada desde el DDL v3.1, y el backend/panel se alinean a ella. Así no migramos dos veces.

## 4. Datos que ya tenemos y a dónde van

Fuentes encontradas (exportes de Traccar, jun-2026):

| Archivo | Filas | Destino en FLOTA |
|---|---|---|
| `serlogin_dispositivos_excel.csv` / `resumen_general.csv` | 33 | `vehiculo` (placa, IMEI → `gps_imei`, `traccar_device_id`), `conductor`, `asignacion_vehiculo` |
| `serlogin_odometro_diario.csv` | 2.696 | `odometro` (fuente = `gps`) |
| `serlogin_kilometraje_diario.csv` | 2.696 | Verificación cruzada del odómetro (no se carga aparte) |
| `serlogin_eventos.csv` | 107.545 | `alerta_rastreo` (solo tipos relevantes: SOS, velocidad, geocerca) |
| `serlogin_rutas_3meses.csv` | 2,75 M | **No** va a la BD transaccional: se queda en Traccar; solo se resumen `viaje`s |

Truco importante: el nombre del dispositivo ya trae los datos, ej.
`18_SERLOGIN_KC781D_AZUL_BAHIA_JUAN_DELGADO` → **unidad 18 · placa KC781D · color AZUL · agencia BAHIA · conductor JUAN DELGADO**. El importador lo parte con una regex y crea todo (vehículo + agencia + conductor + asignación) de una sola vez.

## 5. Migración automática (el "ETL")

Un script único e **idempotente** (se puede correr 100 veces sin duplicar): `api-backend/db/etl/flota/`.

```
1. extraer   → lee los CSV (o directo la API de Traccar, ver §6)
2. staging   → carga cruda a flota_staging.* (tablas temporales)
3. validar   → reporte: placas duplicadas, nombres que no calzan con la regex, km que retroceden
4. transformar + upsert (en este orden, por las llaves foráneas)
      catálogos → agencias → conductores → vehículos → asignaciones → odómetro → alertas
   usando ON CONFLICT (org_id, placa / cedula / traccar_event_id) DO UPDATE
5. reporte final → "33 vehículos, 31 conductores, 2.696 lecturas, 12 filas rechazadas (ver rechazos.csv)"
```

Comando: `npm run etl:flota -- --org=<id> --dry-run` (simula y solo muestra el reporte) y luego sin `--dry-run`.

Garantías: todo en **una transacción** (si algo falla, nada queda a medias); las filas malas van a `rechazos.csv` en vez de frenar todo; el `odometro` incoherente se guarda marcado (no corrompe `km_actuales`).

Datos que los CSV **no** traen y habrá que completar (una sola vez, vía plantilla Excel que el ETL también lee): cédulas de conductores, modelo/marca/año, chasis/motor, documentos (SOAT, matrícula) y sus vencimientos.

## 6. Integración con el panel

Capa por capa, de adentro hacia afuera:

1. **BD** — migración `004_flota_v3.sql` + RLS (ya existe en `rls.sql`).
2. **API** (`api-backend/src/inventario/` → mover a módulo `flota/`) endpoints:
   - `GET /flota/vehiculos`, `GET /flota/vehiculos/:id` (con asignación vigente, docs por vencer, último km)
   - `POST /flota/asignaciones` (cierra la anterior + crea nueva en una transacción)
   - `GET /flota/conductores`, `GET /flota/alertas`, `GET /flota/documentos/por-vencer`
   - `POST /flota/odometro` (valida que no retroceda)
3. **Sincronización Traccar automática** — un *worker* (cron cada 5 min) que:
   - actualiza `gps_lat/gps_lon/ultima_posicion_at` y `km_actuales` de cada vehículo,
   - inserta alertas nuevas (`ON CONFLICT DO NOTHING` por `traccar_event_id`),
   - dispara notificación si hay SOS.
   Esto es el mismo ETL pero incremental: desde ese día **no se vuelve a importar CSV**.
4. **Panel (web-frontend)** — nuevas páginas en `src/app/(app)/flota/`:
   - **Flota** (tabla + mapa con las unidades),
   - **Vehículo** (ficha: datos, asignación actual + historial, docs, odómetro, mantenimientos),
   - **Conductores**, **Documentos por vencer**, **Alertas**.
   - Y enlace con inventario: una orden de trabajo (`ordenes`) cerrada alimenta `mantenimiento_ejecutado` y el próximo km de servicio.

## 7. Fases y orden de ejecución

| Fase | Entregable | Criterio de "listo" |
|---|---|---|
| 0 | Decidir esquema oficial (v3.1) y regenerar migración 004 | `npm run migrate` crea `flota` completo en BD limpia |
| 1 | Catálogos + seed (tipos de vehículo, documentos, servicios, reglas de moto) | Seed corre sin errores |
| 2 | ETL de dispositivos → vehículos/conductores/agencias/asignaciones | Los 33 vehículos aparecen con su asignación vigente |
| 3 | ETL de odómetro y eventos | km_actuales coherentes con Traccar; reporte de rechazos |
| 4 | API `/flota/*` | Pruebas de integridad (`db/pruebas/integridad.sql`) pasan |
| 5 | Panel: lista + ficha de vehículo | Se ve la flota real en el navegador |
| 6 | Worker Traccar incremental + alertas | Posición y km se actualizan solos |
| 7 | Documentos/vencimientos + vínculo con órdenes de mantenimiento | Alertas de SOAT por vencer, próximo servicio calculado |

## 8. Preguntas abiertas (necesito tu respuesta)

1. ¿"El panel" es el **web-frontend** (Next.js de este repo) o el **panel de Traccar**? (el plan asume web-frontend, leyendo de Traccar).
2. ¿Confirmas la v3.1 como esquema oficial (descartar la 004 simple)?
3. ¿Los datos de conductores (cédula, licencia) y documentos del vehículo están en algún Excel/sistema, o hay que levantarlos?
4. ¿A qué **organización** pertenecen las 33 unidades (una sola cooperativa o varias)? Define el `org_id` del import.

# Esquema FLOTA (DDL v3.3)

Fuente: `api-backend/db/ddl_completo.sql`. Todas las tablas operativas llevan `org_id` (cooperativa) con RLS.
`NN` = obligatorio · `UQ` = único · `→` = llave foránea.

## 1. Mapa general

```mermaid
erDiagram
    tipo_vehiculo ||--o{ vehiculo : clasifica
    vehiculo ||--o{ vehiculo_documento : tiene
    tipo_documento ||--o{ vehiculo_documento : tipo
    tipo_documento ||--o{ conductor_documento : tipo
    conductor ||--o{ conductor_documento : tiene
    vehiculo ||--o{ asignacion_vehiculo : "asignado en"
    conductor ||--o{ asignacion_vehiculo : conduce
    agencia ||--o{ asignacion_vehiculo : "sirve en"
    vehiculo ||--o{ vehiculo_org : "tuvieron"
    vehiculo_org ||--o{ vehiculo_propiedad : periodos
    vehiculo ||--o{ traslado_vehiculo : traslados
    vehiculo ||--o{ vehiculo_evento : eventos
    vehiculo ||--o{ odometro : lecturas
    vehiculo ||--o{ llenado_combustible : tanqueos
    vehiculo ||--o{ viaje : recorridos
    conductor ||--o{ viaje : realiza
    vehiculo ||--o{ novedad : reportes
    vehiculo ||--o{ mantenimiento_ejecutado : servicios
    tipo_servicio ||--o{ regla_mantenimiento : define
    tipo_vehiculo ||--o{ regla_mantenimiento : "regla específica"
    regla_mantenimiento ||--o{ mantenimiento_ejecutado : cumple
    vehiculo ||--o{ alerta_rastreo : genera
    geocerca ||--o{ alerta_rastreo : dispara
    capacitacion ||--o{ capacitacion_asistente : asistentes
    conductor ||--o{ capacitacion_asistente : asiste
```

## 2. Tablas por bloque

### Catálogos (sin org_id, compartidos)
| Tabla | Qué es | Columnas clave |
|---|---|---|
| `tipo_vehiculo` | moto, auto, camioneta, camión, bus | `codigo` UQ, `nombre`, `categoria` |
| `tipo_documento` | SOAT, matrícula, revisión, cédula, licencia | `codigo` UQ, `aplica_a` = vehiculo \| conductor |
| `tipo_servicio` | cambio de aceite, frenos, llantas… | `codigo` UQ, `categoria_vehiculo` |

### Núcleo
| Tabla | Qué es | Columnas clave |
|---|---|---|
| `vehiculo` | La unidad | `org_id` = cooperativa **actual**, `placa` UQ en todo el sistema, `tipo_vehiculo_id` →, `numero_unidad`, `color`, `marca`, `modelo`, `anio`, `chasis`, `motor`, `cilindraje`, `km_actuales` NN, `estado` (operativo \| taller \| no_operativa \| baja), `traccar_device_id` UQ por org, `gps_imei`, `gps_lat/lon`, `ultima_posicion_at`, `deleted_at` |
| `conductor` | El chofer (no necesita usuario del sistema) | `cedula` UQ por org (10 dígitos), `nombre`, `telefono`, `licencia_tipo/numero/vencimiento`, `activo` |
| `agencia` | Agencia de la cooperativa (Matriz, Manta, Bahía…). Solo de organizaciones `cliente` | `org_id`, `nombre` UQ por org, `direccion`, `ciudad`, `provincia`, `lat/lon`, `activo` |
| `asignacion_vehiculo` | Qué vehículo sirve a qué agencia y con quién | `vehiculo_id` →, `agencia_id` →, `conductor_id` → (opcional: moto sin conductor), `fecha_inicio` NN, `fecha_fin` (NULL = vigente), `motivo_cambio` |
| `vehiculo_evento` | Bitácora de la moto (reemplaza `movimientos_flota_*.csv`) | `vehiculo_id`, `tipo` (baja \| retiro_taller \| reemplazo \| traslado), `fecha`, `motivo`, `fuente`, `traslado_id`. Solo se agregan. |
| `vehiculo_documento` | SOAT, matrícula, etc. del vehículo | `vehiculo_id` →, `tipo_documento_id` →, `numero`, `emitido_en`, `vencimiento`, `en_tramite` |
| `conductor_documento` | Cédula, licencia, certificado médico | `conductor_id` →, `tipo_documento_id` →, `numero`, `emitido_en`, `vencimiento`, `en_tramite` |

### Traslado entre cooperativas (3.3)
| Tabla | Qué es | Columnas clave |
|---|---|---|
| `vehiculo_org` | Organizaciones que **han tenido** la moto | PK (`org_id`, `vehiculo_id`). Las tablas hijas apuntan aquí con su llave compuesta. |
| `vehiculo_propiedad` | Períodos de cada dueña | `vehiculo_id`, `org_id`, `desde` (incl.; `-infinity` = desde siempre), `hasta` (excl.; NULL = vigente), `traslado_id`. Sin solapes. |
| `traslado_vehiculo` | El trámite | `vehiculo_id`, `org_origen_id`, `org_destino_id`, `fecha_efectiva`, `km_al_traslado`, `motivo`, `estado`, quién lo pidió y ejecutó |

Función `flota.trasladar_vehiculo(vehiculo, org_destino, fecha, motivo)`: solo SERLOGIN; rechaza moto de baja, con orden o viaje abierto, fecha futura o con registros de la cooperativa de origen desde esa fecha; cierra la asignación, cierra y abre el período, cambia la dueña, suelta el GPS si el servidor Traccar no es el mismo y registra el evento.

### Operación diaria
| Tabla | Qué es | Columnas clave |
|---|---|---|
| `odometro` | Lecturas de km | `vehiculo_id`, `fecha`, `km`, `fuente` (gps \| orden \| manual), `verificado`, `incoherente` |
| `llenado_combustible` | Cada tanqueada | `vehiculo_id`, `conductor_id`, `km_actual`, `km_anterior`, `galones`, `costo_total`, `rendimiento_km_gal` (calculado), `estacion`, `fecha` |
| `viaje` | Recorrido con inicio y fin | `vehiculo_id`, `conductor_id`, `km_inicio`, `km_fin`, `origen`, `destino`, `ruta_geojson`, `inicio_at`, `fin_at` |
| `capacitacion` | Charlas de seguridad vial | `tipo`, `nombre`, `fecha`, `lugar`, `instructor`, `agencia_id` |
| `capacitacion_asistente` | Quién asistió | `cap_id` →, `conductor_id` → (opcional), `nombre`, `cedula`, `puntaje` 0-100, `aprobado`, `vencimiento` |

### Mantenimiento
| Tabla | Qué es | Columnas clave |
|---|---|---|
| `regla_mantenimiento` | Cada cuántos km/días toca un servicio | `tipo_servicio_id` →, `tipo_vehiculo_id` → (opcional), `intervalo_km`, `intervalo_dias` (al menos uno) |
| `mantenimiento_ejecutado` | Lo que realmente se hizo | `vehiculo_id`, `regla_id`, `orden_id`, `km_ejecucion`, `fecha`, `proximo_km`, `proxima_fecha` |
| `novedad` | Falla o desgaste reportado | `vehiculo_id` NN, `conductor_id` (opcional), `descripcion`, `urgencia` (emergencia \| rutina), `origen`, `estado` (abierta \| cerrada), `orden_cierre_id` |
| `modelo_lubricante` | Qué aceite usa cada modelo | `modelo` (citext), `producto_id` |

### Rastreo (Traccar)
| Tabla | Qué es | Columnas clave |
|---|---|---|
| `integracion_traccar` | Servidor Traccar por organización | `base_url`, `usuario`, `token_cifrado` |
| `geocerca` | Zonas de control | `traccar_geofence_id` UQ, `tipo_geocerca` (circular \| poligono), `centro_lat/lon`, `radio`, `poligono` |
| `alerta_rastreo` | Eventos de Traccar | `traccar_event_id` UQ, `vehiculo_id`, `geocerca_id`, `tipo` (geocerca_in/out, velocidad, encendido, apagado, sos), `severidad`, `lat/lon`, `velocidad_kmh`, `ocurrido_en`, `procesada` |

### Vistas
- `registry.v_cooperativa` (esquema `registry`): las cooperativas cliente (`org_id`, `slug`, `nombre`, `estado`). Con RLS de quien consulta: una cooperativa se ve a sí misma; SERLOGIN las ve todas.
- `v_documento_estado`: calcula vigente / por vencer / vencido de los documentos (no hay columna `estado`).
- `v_historial_tecnico_vehiculo`: odómetro, mantenimientos, órdenes y novedades abiertas de las motos de la organización actual, incluidos los de cooperativas anteriores. Sin personas ni conductores.
- `v_vehiculo_anterior`: ficha mínima (placa, tipo, marca, modelo, año y período) de las motos que la organización tuvo y ya no son suyas. Sin GPS, km ni estado.
- `v_cambio_aceite_moto` y `v_medicion_llanta_moto`: fuentes de `v_estado_aceite` y `v_tendencia_llantas`; leen la historia completa de la moto para que el ciclo de aceite y el desgaste de llantas sigan al vehículo y no a la cooperativa.

## 3. Reglas que el esquema impone
1. El km de un vehículo **nunca retrocede**. Una lectura que baja se guarda como `incoherente` y no actualiza `km_actuales`.
2. Un vehículo o un conductor **no pueden estar en dos asignaciones que se crucen** en el tiempo (restricción de exclusión). Cerrar es poner `fecha_fin`, nunca borrar.
3. `vehiculo.estado = 'baja'` ⇔ `deleted_at` tiene valor.
4. Una `novedad` está `cerrada` ⇔ tiene `cerrado_en`. Siempre va ligada a una moto.
5. Geocerca circular exige centro y radio; poligonal exige polígono.
6. Regla de mantenimiento: al menos `intervalo_km` o `intervalo_dias`; hay una general por tipo de servicio y una más específica por tipo de vehículo que la sustituye.
7. Cédula del conductor: 10 dígitos, única por organización.
8. Lat/lon dentro de rango; galones > 0; km ≥ 0.
9. La placa es única en todo el sistema (es de la moto, no de la cooperativa).
10. La cooperativa de una moto solo cambia con `flota.trasladar_vehiculo()`. Los hechos ya registrados conservan la organización de su fecha.
11. Un hecho nuevo (orden, lectura, novedad, mantenimiento, asignación, evento…) debe caer dentro de un período en que su organización tenía la moto. Lo mismo al cambiar su fecha, su moto o su organización. En un período ya cerrado solo escribe SERLOGIN.
12. Los eventos de la moto no se editan ni se borran.
13. Una cooperativa es una organización de tipo `cliente` (Calceta, Chone, 15 de Abril…): `registry.v_cooperativa` las lista, sin SERLOGIN ni Segurimax. Solo ellas tienen agencias (trigger `agencia_en_cooperativa`): SERLOGIN no es una cooperativa y, para crear una agencia, indica en cuál. Las agencias y los conductores cuelgan de la cooperativa, nunca de SERLOGIN; la moto sí puede estar en el stock de SERLOGIN hasta su traslado (regla 15).
14. Una cooperativa nueva nace en `central` (de ahí viene su `org_id`, su RUC y su uuid); en el ERP solo se registra la réplica `registry.organizacion` (`org_id`, `slug`, `nombre`, tipo `cliente`), y únicamente con la plataforma (seguridad por fila). El `org_id` y el `slug` no se repiten entre las activas. Estados: activa ↔ suspendida; la baja es definitiva y se guarda como estado `baja` con `deleted_at` (libera el slug y la saca de `registry.v_cooperativa`).
15. **La moto nace como stock de SERLOGIN** (la registra SERLOGIN y queda en su organización) y se traslada a la cooperativa con `flota.trasladar_vehiculo()`. El destino de un traslado es una cooperativa cliente o SERLOGIN (devolver la moto a su stock); no otras organizaciones.
16. Un evento `traslado` lleva su `traslado_id` y ningún otro tipo de evento lo lleva (`ck_vehiculo_evento_traslado`): no se puede falsificar un traslado a mano.
17. La baja de una moto deja sola su evento `baja` (trigger `baja_evento`, `fuente = 'sistema'`). El motivo es opcional: quien da la baja lo declara con `set_config('flota.motivo_baja', '...', true)` en su transacción; si no, queda «Baja del vehículo».

## 4. Nota
La migración `004_flota.sql` es una versión simple antigua (otro modelo, estados distintos). Este documento describe la v3.3 del DDL completo; las bases creadas con 3.2 se actualizan con `db/migrations/012_flota_traslados.sql`, `013_flota_traslados_correcciones.sql`, `014_cooperativa_y_agencia.sql` y `015_traslado_y_bitacora.sql`.

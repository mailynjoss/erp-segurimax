# Esquema FLOTA (DDL v3.1)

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
| `vehiculo` | La unidad | `placa` UQ, `tipo_vehiculo_id` →, `numero_unidad`, `color`, `marca`, `modelo`, `anio`, `chasis`, `motor`, `cilindraje`, `km_actuales` NN, `estado` (operativo \| taller \| baja), `traccar_device_id` UQ, `gps_imei`, `gps_lat/lon`, `ultima_posicion_at`, `deleted_at` |
| `conductor` | El chofer (no necesita usuario del sistema) | `cedula` UQ por org (10 dígitos), `nombre`, `telefono`, `licencia_tipo/numero/vencimiento`, `activo` |
| `asignacion_vehiculo` | Qué vehículo sirve a qué agencia y con quién | `vehiculo_id` →, `cliente_agencia_id`, `conductor_id` →, `fecha_inicio` NN, `fecha_fin` (NULL = vigente), `motivo_cambio` |
| `vehiculo_documento` | SOAT, matrícula, etc. del vehículo | `vehiculo_id` →, `tipo_documento_id` →, `numero`, `emitido_en`, `vencimiento`, `en_tramite` |
| `conductor_documento` | Cédula, licencia, certificado médico | `conductor_id` →, `tipo_documento_id` →, `numero`, `emitido_en`, `vencimiento`, `en_tramite` |

### Operación diaria
| Tabla | Qué es | Columnas clave |
|---|---|---|
| `odometro` | Lecturas de km | `vehiculo_id`, `fecha`, `km`, `fuente` (gps \| orden \| manual), `verificado`, `incoherente` |
| `llenado_combustible` | Cada tanqueada | `vehiculo_id`, `conductor_id`, `km_actual`, `km_anterior`, `galones`, `costo_total`, `rendimiento_km_gal` (calculado), `estacion`, `fecha` |
| `viaje` | Recorrido con inicio y fin | `vehiculo_id`, `conductor_id`, `km_inicio`, `km_fin`, `origen`, `destino`, `ruta_geojson`, `inicio_at`, `fin_at` |
| `capacitacion` | Charlas de seguridad vial | `tipo`, `nombre`, `fecha`, `lugar`, `instructor`, `cliente_agencia_id` |
| `capacitacion_asistente` | Quién asistió | `cap_id` →, `conductor_id` → (opcional), `nombre`, `cedula`, `puntaje` 0-100, `aprobado`, `vencimiento` |

### Mantenimiento
| Tabla | Qué es | Columnas clave |
|---|---|---|
| `regla_mantenimiento` | Cada cuántos km/días toca un servicio | `tipo_servicio_id` →, `tipo_vehiculo_id` → (opcional), `intervalo_km`, `intervalo_dias` (al menos uno) |
| `mantenimiento_ejecutado` | Lo que realmente se hizo | `vehiculo_id`, `regla_id`, `orden_id`, `km_ejecucion`, `fecha`, `proximo_km`, `proxima_fecha` |
| `novedad` | Falla o desgaste reportado | `vehiculo_id` o `conductor_id`, `descripcion`, `urgencia` (baja \| normal \| alta \| critica), `origen`, `estado` (abierta \| cerrada), `orden_cierre_id` |
| `modelo_lubricante` | Qué aceite usa cada modelo | `modelo` (citext), `producto_id` |

### Rastreo (Traccar)
| Tabla | Qué es | Columnas clave |
|---|---|---|
| `integracion_traccar` | Servidor Traccar por organización | `base_url`, `usuario`, `token_cifrado` |
| `geocerca` | Zonas de control | `traccar_geofence_id` UQ, `tipo_geocerca` (circular \| poligono), `centro_lat/lon`, `radio`, `poligono` |
| `alerta_rastreo` | Eventos de Traccar | `traccar_event_id` UQ, `vehiculo_id`, `geocerca_id`, `tipo` (geocerca_in/out, velocidad, encendido, apagado, sos), `severidad`, `lat/lon`, `velocidad_kmh`, `ocurrido_en`, `procesada` |

### Vistas
- `v_documento_estado`: calcula vigente / por vencer / vencido de los documentos (no hay columna `estado`).

## 3. Reglas que el esquema impone
1. El km de un vehículo **nunca retrocede**. Una lectura que baja se guarda como `incoherente` y no actualiza `km_actuales`.
2. Un vehículo o un conductor **no pueden estar en dos asignaciones que se crucen** en el tiempo (restricción de exclusión). Cerrar es poner `fecha_fin`, nunca borrar.
3. `vehiculo.estado = 'baja'` ⇔ `deleted_at` tiene valor.
4. Una `novedad` está `cerrada` ⇔ tiene `cerrado_en`. Debe tener vehículo o conductor.
5. Geocerca circular exige centro y radio; poligonal exige polígono.
6. Regla de mantenimiento: al menos `intervalo_km` o `intervalo_dias`; hay una general por tipo de servicio y una más específica por tipo de vehículo que la sustituye.
7. Cédula del conductor: 10 dígitos, única por organización.
8. Lat/lon dentro de rango; galones > 0; km ≥ 0.

## 4. Nota
La migración `004_flota.sql` actual es una versión simple (otro modelo, estados distintos). Este documento describe la v3.1 del DDL completo.

# Dominios (en orden)

Cada dominio = una rama `dominio/<nombre>` y se entrega completo: dominio + casos de uso + infraestructura (adaptador en memoria primero, luego Postgres y HTTP). No se pasa al siguiente hasta que el responsable integre a `main`.
Listo cuando: pruebas unitarias de sus reglas pasan y el responsable lo integra.

## 1. vehiculo  ← EMPEZAR AQUÍ
Tablas: `flota.vehiculo`, `flota.tipo_vehiculo`.
Es el tronco del esquema; casi todo cuelga de él.
Reglas: placa obligatoria, anio 1900–2100, cilindraje > 0, km ≥ 0; el km nunca retrocede; baja ⇔ `deleted_at`.
Casos de uso: registrar, actualizar km, dar de baja, listar.

## 2. conductor
Tabla: `flota.conductor`. Regla: cédula de 10 dígitos, única por organización.

## 3. asignacion
Tabla: `flota.asignacion_vehiculo`. Regla: sin solapes por vehículo ni por conductor; cerrar = poner `fecha_fin`, nunca borrar.

## 4. documentos
Tablas: `flota.vehiculo_documento`, `flota.conductor_documento`, `flota.tipo_documento`.
Estado vigente / por vencer / vencido se calcula por fecha, no se guarda.

## 5. operacion
Tablas: `flota.odometro`, `flota.llenado_combustible`, `flota.viaje`.
Una lectura de odómetro que retrocede se guarda como incoherente y no actualiza el km del vehículo.

## 6. mantenimiento
Tablas: `flota.regla_mantenimiento`, `flota.mantenimiento_ejecutado`, `flota.novedad`, `flota.tipo_servicio`, `flota.modelo_lubricante`.
Reglas: la regla exige `intervalo_km` o `intervalo_dias`; novedad cerrada ⇔ tiene `cerrado_en`.

## 7. rastreo (Traccar)
Tablas: `flota.integracion_traccar`, `flota.geocerca`, `flota.alerta_rastreo`.
Último por depender del servidor Traccar externo; se trabaja contra un adaptador simulado.

Fuera de esta etapa: `capacitacion` y `capacitacion_asistente`.

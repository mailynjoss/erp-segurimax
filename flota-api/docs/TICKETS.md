# Dominios (en orden)

Cada dominio = una rama `dominio/<nombre>` y se entrega completo: dominio + casos de uso + infraestructura (adaptador en memoria primero, luego Postgres y HTTP). No se pasa al siguiente hasta que el responsable integre a `main`.
Listo cuando: pruebas unitarias de sus reglas pasan y el responsable lo integra.
Esquema de referencia: DDL v3.3 (`db/`), descrito en `docs/ESQUEMA_FLOTA.md`.

## 1. vehiculo  ← EMPEZAR AQUÍ
Tablas: `flota.vehiculo`, `flota.tipo_vehiculo`.
Es el tronco del esquema; casi todo cuelga de él.
Reglas: placa obligatoria y única en todo el sistema, anio 1900–2100, cilindraje > 0, km ≥ 0; el km nunca retrocede; baja ⇔ `deleted_at`; estados operativo / taller / no operativa / baja.
Casos de uso: registrar, actualizar km, cambiar estado, dar de baja, listar y consultar.

## 2. agencia y asignacion
Tablas: `flota.agencia`, `flota.asignacion_vehiculo`.
Reglas: la agencia es de la cooperativa (`org_id`); sin solapes por vehículo ni por conductor; cerrar = poner `fecha_fin`, nunca borrar; una moto puede estar sin conductor.

## 3. evento y traslado
Tablas: `flota.vehiculo_evento`, `flota.traslado_vehiculo`, `flota.vehiculo_propiedad`, `flota.vehiculo_org`.
Reglas: los eventos solo se agregan. El traslado entre cooperativas lo ejecuta SERLOGIN con `flota.trasladar_vehiculo()`; la API lo invoca y lee el trámite, no reimplementa la regla. Vistas: `v_vehiculo_anterior` y `v_historial_tecnico_vehiculo`.

## 4. novedad
Tabla: `flota.novedad`.
Reglas: siempre ligada a una moto; urgencia emergencia | rutina; cerrada ⇔ tiene `cerrado_en`. Pendiente de esquema antes de empezar: número correlativo NOV-0001, auditoría, no borrar, cierre con la orden que la resolvió y catálogo cerrado de origen (guía 06 del panel).

## 5. mantenimiento
Tablas: `flota.regla_mantenimiento`, `flota.mantenimiento_ejecutado`, `flota.tipo_servicio`, `flota.modelo_lubricante`.
Vistas: `v_estado_aceite`, `v_tendencia_llantas`, `v_mantenimiento_pendiente`.
Reglas: la regla exige `intervalo_km` o `intervalo_dias`.

## 6. conductor
Tabla: `flota.conductor`. Regla: cédula de 10 dígitos, única por organización. Dato personal: solo el administrador lo ve.

## 7. documentos
Tablas: `flota.vehiculo_documento`, `flota.conductor_documento`, `flota.tipo_documento`.
Estado vigente / por vencer / vencido se calcula por fecha, no se guarda.

## 8. operacion
Tablas: `flota.odometro`, `flota.llenado_combustible`, `flota.viaje`.
Una lectura de odómetro que retrocede se guarda como incoherente y no actualiza el km del vehículo.

## 9. rastreo (Traccar)
Tablas: `flota.integracion_traccar`, `flota.geocerca`, `flota.alerta_rastreo`.
Último por depender del servidor Traccar externo; se trabaja contra un adaptador simulado.

Fuera de esta etapa: `capacitacion` y `capacitacion_asistente`.

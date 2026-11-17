# Tickets (en orden)

## Ticket 1 — Vehiculo (rama: `feat/vehiculo-dominio`)  ← EMPEZAR AQUÍ
Tabla: `flota.vehiculo` (+ catálogo `flota.tipo_vehiculo`).
Por qué primero: es el tronco del esquema; casi todo lo demás (asignación, odómetro, documentos) cuelga de ella.
Alcance:
- Entidad `Vehiculo` en `src/domain` con sus validaciones: placa obligatoria, anio 1900–2100, cilindraje > 0, km >= 0, regla 3 (baja ⇔ deleted_at), regla 1 (km no retrocede).
- Puerto `VehiculoRepository` en `src/application`.
- Casos de uso: registrar vehículo, actualizar km, dar de baja, listar.
- Adaptador **en memoria** (sin BD).
Listo cuando: pruebas unitarias de las reglas 1 y 3 pasan y el PR está aprobado.
No incluye: Postgres, HTTP, asignaciones.

## Ticket 2 — Conductor (rama: `feat/conductor-dominio`)
Tabla: `flota.conductor`. Regla 5 (cédula). Mismo patrón que el Ticket 1.

## Ticket 3 — Asignación (rama: `feat/asignacion-dominio`)
Tabla: `flota.asignacion_vehiculo`. Regla 2 (sin solapes; cerrar con `fecha_fin`).

## Ticket 4 — Adaptador Postgres (rama: `feat/adaptador-postgres`)
Mismas pruebas del adaptador en memoria, ahora contra la BD local.

## Ticket 5 — API REST (rama: `feat/api-rest`)
Endpoints y OpenAPI de vehículos, conductores y asignaciones.

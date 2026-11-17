# Reglas para trabajar en flota-api (obligatorias)

Este archivo lo lee Claude Code al iniciar. Aplica a quien programe aquí (pasante 001 y su asistente).

## Alcance
- Solo se trabaja el dominio **Flota**. El contrato es `docs/ESQUEMA_FLOTA.md` y `db/02_flota.sql`.
- NO modificar `db/02_flota.sql` (es copia del DDL oficial). Si falta algo, se pide un cambio al responsable.
- `db/01_stubs.sql` son tablas de otros dominios, solo para que las FK carguen. No construir lógica sobre ellas.

## Arquitectura hexagonal
- `src/domain`: entidades y reglas, sin dependencias externas (ni BD, ni HTTP, ni librerías).
- `src/application`: casos de uso y puertos (interfaces de repositorio).
- `src/adapters/in` (HTTP) y `src/adapters/out` (memory/ y postgres/). El adaptador memory va primero.
- El dominio nunca importa de adapters.

## Ramas y commits
- `main` y `develop` están protegidas: NUNCA push directo. Todo por Pull Request hacia `develop`.
- Una rama por ticket: `feat/<tema>` o `fix/<tema>`, creada desde `develop`.
- Commits pequeños con prefijo: `feat:`, `fix:`, `test:`, `docs:`, `chore:`.
- No hacer `git push --force`, no reescribir historial, no mergear sin aprobación del responsable.

## Calidad
- Cada regla de dominio lleva prueba unitaria antes de dar el ticket por listo.
- Un ticket = un cambio acotado. No refactorizar ni tocar cosas fuera del ticket.

## Seguridad
- Solo datos sintéticos. Prohibido: datos reales (conductores, placas, ubicaciones), `.env`, credenciales, CSV/Excel de Traccar.
- Nunca subir secretos. Si aparece uno, avisar al responsable.

## Reglas de dominio (cada una con prueba)
1. El km de un vehículo nunca retrocede.
2. Un vehículo o un conductor no pueden estar en dos asignaciones que se crucen en el tiempo; cerrar = poner `fecha_fin`, nunca borrar.
3. `estado = 'baja'` ⇔ `deleted_at` tiene valor.
4. Novedad cerrada ⇔ tiene `cerrado_en`; debe tener vehículo o conductor.
5. Cédula: 10 dígitos, única por organización.
6. Regla de mantenimiento: al menos `intervalo_km` o `intervalo_dias`.

## Orden de trabajo
Ver `docs/TICKETS.md`. Empezar por el Ticket 1 y no saltar al siguiente sin PR aprobado.

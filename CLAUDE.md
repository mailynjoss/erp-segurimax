# Reglas para trabajar en flota-api (obligatorias)

Este archivo lo lee Claude Code al iniciar. Aplica a quien programe aquí y a su asistente.

## Alcance
- Solo se trabaja el dominio **Flota**. El contrato es `docs/ESQUEMA_FLOTA.md` y `db/02_flota.sql`.
- NO modificar `db/02_flota.sql` (es copia del DDL oficial). Si falta algo, se pide un cambio al responsable.
- `db/01_stubs.sql` son tablas de otros dominios, solo para que las FK carguen. No construir lógica sobre ellas.

## Tecnología (obligatoria, igual que el ERP)
- **Java 17, Spring Boot 4.1.1, Maven**, acceso a datos con **JDBC** (`spring-boot-starter-jdbc`) y PostgreSQL. Sin JPA/Hibernate.
- Paquete base: `com.serlogin.api.flota.<dominio>`. Así el código se integra al ERP copiando el paquete.
- Pruebas con JUnit 5. Las reglas de dominio se prueban sin levantar Spring.

## Arquitectura hexagonal
Cada dominio vive en `src/main/java/com/serlogin/api/flota/<dominio>/` con tres capas:
- `domain/`: entidades y reglas, sin dependencias externas (ni BD, ni HTTP, ni Spring).
- `application/`: casos de uso y puertos (interfaces de repositorio).
- `infrastructure/`: adaptadores (HTTP, memoria, Postgres). La API y la BD son infraestructura, no dominios. El adaptador en memoria va primero.
- `domain/` y `application/` nunca importan de `infrastructure/`.

## Ramas y commits
- `main` es solo del responsable: NUNCA hacer push ni merge a `main`. El responsable integra.
- Se trabaja en una rama por dominio: `dominio/vehiculo`, `dominio/conductor`, `dominio/asignacion`, etc. Una a la vez, en el orden de `docs/TICKETS.md`.
- Commits pequeños y claros con prefijo: `feat:`, `fix:`, `test:`, `docs:`, `chore:`.
- No usar `git push --force`, no reescribir historial y no añadir líneas de coautor en los commits.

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
Ver `docs/TICKETS.md`. Empezar por el Ticket 1 y no pasar al siguiente hasta que el responsable lo integre.

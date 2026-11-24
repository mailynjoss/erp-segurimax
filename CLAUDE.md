# Reglas para trabajar en flota-api (obligatorias)

Este archivo lo lee Claude Code al iniciar. Aplica a quien programe aquí y a su asistente.

## Alcance
- Solo se trabaja el dominio **Flota**. El contrato es `docs/ESQUEMA_FLOTA.md` y el DDL oficial v3.3 en `db/`.
- NO modificar `db/00_ddl_oficial.sql` ni `db/01_rls_oficial.sql`: son copia del DDL oficial de `serlogin_erp` (carpeta `SISTEMA INVENTARIO/api-backend/db`). Si falta algo, se pide un cambio al responsable; él actualiza el DDL oficial y se sincroniza en una rama `chore/esquema-*`.
- `db/02_seed_sintetico.sql` son datos inventados para desarrollar. El DDL incluye tablas de otros dominios (inventario, órdenes, incidentes…): no construir lógica sobre ellas.

## Tecnología (obligatoria, igual que el proyecto Kumbria)
- **Java 17, Spring Boot 4.1.1, Maven**, acceso a datos con **JPA** (`spring-boot-starter-data-jpa`: Spring Data JPA + Hibernate) y PostgreSQL. **Hibernate nunca crea ni modifica la base** (`ddl-auto=none`): el esquema es el DDL oficial de `db/`. Entidades solo con las columnas del dominio; `org_id` y la placa son `updatable = false`.
- Paquete base: `com.serlogin.api.flota.<dominio>`. Así el código se integra al ERP copiando el paquete.
- Pruebas con JUnit 5. Las reglas de dominio se prueban sin levantar Spring.

## Arquitectura hexagonal (misma estructura que el proyecto Kumbria / ku-catastro-backend)
Cada dominio vive en `src/main/java/com/serlogin/api/flota/<dominio>/` con tres capas:
- `domain/`: entidades y reglas, sin dependencias externas (ni BD, ni HTTP, ni Spring). Sus errores van en `domain/exceptions/` (`<X>InvalidException`, `<X>NotFoundException`, `<X>ConflictException`).
- `application/`: `in/` (caso de uso `Manage<X>UseCase` y `command/`), `out/` (puerto `<X>RepositoryPort`) y `<X>Service`.
- `infrastructure/`: `config/` (`<X>BeanConfig`, arma el caso de uso), `persistence/jpa/` (`<X>JpaAdapter`, implementa el puerto, con `entity/` y `repository/`) y `web/` (`<X>Controller` y `dto/` con `<X>Request` y `<X>Response`). El repositorio en memoria que usan las pruebas de los casos de uso (`InMemory<X>Repository`) va en `src/test`, no en `src/main`.
- `domain/` y `application/` nunca importan de `infrastructure/`.

```
<dominio>/
  application/  in/ (Manage<X>UseCase, command/Register<X>Command) · out/ <X>RepositoryPort · <X>Service
  domain/       <X> · exceptions/
  infrastructure/
    config/                  <X>BeanConfig
    persistence/jpa/         <X>JpaAdapter · entity/ <X>JpaEntity · repository/ <X>JpaRepository
    web/                     <X>Controller · dto/ (<X>Request, <X>Response con fromDomain)
src/test/.../infrastructure/memory/   InMemory<X>Repository (solo para pruebas)
shared/
  application/               Contexto (cooperativa, plataforma, usuario)
  domain/                    catalog/ · exceptions/
  infrastructure/            web/GlobalExceptionHandler · security/ · jpa/ContextoJpa · config/
```
Es el mismo modelo de Kumbria: el adaptador (`<X>JpaAdapter`) convierte dominio ↔ entidad y traduce los errores de la base; la entidad (`<X>JpaEntity`) mapea la tabla; el repositorio (`<X>JpaRepository`) es la interfaz de Spring Data. Diferencias a propósito: la **cooperativa sale de la autenticación**, no de la ruta (en Kumbria el `tenantId` viaja en la URL), y cada operación del adaptador es una transacción que **declara primero la cooperativa** con `ContextoJpa.declarar(...)` (`set_config('app.org_id', …, true)`), porque la base aplica seguridad por fila.

## Cooperativas (tenant) y seguridad por fila
- La cooperativa es la organización: cada tabla operativa lleva `org_id` y la base aplica RLS.
- La API se conecta como **`serlogin_app`** (no superusuario). Al empezar cada transacción declara el contexto con `set_config('app.org_id', …, true)` y `set_config('app.usuario_id', …, true)` (modo local: nunca de sesión). El `org_id` sale de la autenticación, nunca del cuerpo de la petición.
- Sin `app.org_id` declarado no se ve nada. SERLOGIN (plataforma) ve todo.
- Las pruebas de integración usan la base local con `rls.sql` cargado, para que un error de aislamiento se note.

## Ramas y commits
- `main` es solo del responsable: NUNCA hacer push ni merge a `main`. El responsable integra.
- Se trabaja en una rama por dominio: `dominio/vehiculo`, `dominio/conductor`, `dominio/asignacion`, etc. Una a la vez, en el orden de `docs/TICKETS.md`.
- Los cambios de esquema van en ramas `chore/esquema-*`, que integra el responsable antes de los dominios que dependen de ellos.
- Commits pequeños y claros con prefijo: `feat:`, `fix:`, `test:`, `docs:`, `chore:`.
- No usar `git push --force`, no reescribir historial y no añadir líneas de coautor en los commits.

## Calidad
- Cada regla de dominio lleva prueba unitaria antes de dar el ticket por listo.
- Un ticket = un cambio acotado. No refactorizar ni tocar cosas fuera del ticket.

## Seguridad
- Solo datos sintéticos. Prohibido: datos reales (conductores, placas, ubicaciones), `.env`, credenciales, CSV/Excel de Traccar.
- Nunca subir secretos. Si aparece uno, avisar al responsable.
- Los datos personales (conductor) solo los ve el administrador; el historial técnico de una moto nunca los incluye.

## Reglas de dominio (cada una con prueba)
1. El km de un vehículo nunca retrocede.
2. Un vehículo o un conductor no pueden estar en dos asignaciones que se crucen en el tiempo; cerrar = poner `fecha_fin`, nunca borrar. Una moto puede estar sin conductor.
3. `estado = 'baja'` ⇔ `deleted_at` tiene valor. Estados: operativo, taller, no operativa, baja.
4. Novedad cerrada ⇔ tiene `cerrado_en`; siempre va ligada a una moto (el conductor es opcional). Urgencia: emergencia o rutina.
5. Cédula: 10 dígitos, única por organización.
6. Regla de mantenimiento: al menos `intervalo_km` o `intervalo_dias`.
7. La placa es única en todo el sistema (es de la moto, no de la cooperativa).
8. La cooperativa de una moto solo cambia con `flota.trasladar_vehiculo()` (lo ejecuta SERLOGIN). Los hechos ya registrados conservan la organización de su fecha.
9. Los eventos de la moto (baja, retiro a taller, reemplazo, traslado) solo se agregan; no se editan ni se borran.

## Orden de trabajo
Ver `docs/TICKETS.md`. Empezar por el Ticket 1 y no pasar al siguiente hasta que el responsable lo integre.

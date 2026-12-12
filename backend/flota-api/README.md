# flota-api

API del dominio **Flota** de SERLOGIN ERP (vehículos, agencias, asignaciones, eventos y traslados, novedades, mantenimiento, conductores, documentos, operación, rastreo).
Arquitectura **hexagonal**: dominio y casos de uso no dependen de la base de datos.

## Contrato
- Esquema: [docs/ESQUEMA_FLOTA.md](docs/ESQUEMA_FLOTA.md) (DDL v3.3).
- DDL: `../../database/erp/ddl_completo.sql` y `../../database/erp/rls.sql` (el DDL oficial de `serlogin_erp`, en la carpeta `database/erp` del ERP; aquí no hay copia). Se cargan completos: el esquema real, con sus llaves compuestas, triggers y seguridad por fila. No se editan aquí.
- Semilla: `db/02_seed_sintetico.sql` (datos inventados: dos cooperativas demo y SERLOGIN).

## Base de datos local (datos sintéticos)
```bash
docker compose up -d          # Postgres en 127.0.0.1:5434, usuario flota / flota_dev (superusuario, solo para cargar)
docker compose down -v        # borrar y empezar limpio
```
La API se conecta con el rol **`serlogin_app`** (sin superusuario, con RLS): `postgres://serlogin_app:serlogin_app_local@127.0.0.1:5434/flota_dev`.
Cada transacción declara su cooperativa con `app.org_id`; sin eso no se ve ninguna fila.

## Tecnología
Java 17 · Spring Boot 4.1.1 · Maven · JPA (Spring Data + Hibernate) + PostgreSQL, igual que el proyecto Kumbria. Hibernate no toca el esquema: lo da `db/`.

## Compilar y ejecutar
```bash
./mvnw test                   # pruebas (en Windows: mvnw.cmd test)
./mvnw package                # compila y arma el jar
./mvnw spring-boot:run        # arranca en http://127.0.0.1:8081 (necesita la base local arriba)
```
La conexión se puede cambiar con `DB_URL`, `DB_USER` y `DB_PASSWORD`.

## Validar antes de integrar
```bash
./scripts/validar.sh               # pruebas + arquitectura + contrato con el DDL + higiene
./scripts/validar.sh --sin-tests   # solo las revisiones rápidas
```
Falla (exit 1) si `domain`/`application` importan Spring, JPA o JDBC, si el enum de categorías no coincide con el DDL, si faltan pruebas o si hay archivos sensibles. Guía de un dominio concreto: [docs/GUIA_TIPO_VEHICULO.md](docs/GUIA_TIPO_VEHICULO.md).

## Estructura (la misma del proyecto Kumbria / ku-catastro-backend)
```
src/main/java/com/serlogin/api/flota/
  <dominio>/                 vehiculo, asignacion, novedad, ...
    application/             in/ (caso de uso + command/) · out/ (puerto) · <X>Service
    domain/                  entidades y reglas (sin dependencias externas) · exceptions/
    infrastructure/
      config/                <X>BeanConfig
      persistence/jpa/       <X>JpaAdapter · entity/ · repository/ (Postgres)
      web/                   <X>Controller · dto/ (<X>Request, <X>Response)
  shared/                    Contexto, catálogos, excepciones, GlobalExceptionHandler, seguridad
src/test/java/...            pruebas, y los InMemory<X>Repository que usan los casos de uso
```
La API y la base de datos son infraestructura de cada dominio, no dominios aparte. Detalle y diferencia con Kumbria (la cooperativa sale de la autenticación, no de la ruta): `CLAUDE.md`.

## Probar la API en local
Con la base arriba (`docker compose up -d`) y el perfil local, que identifica por cabeceras (solo desarrollo):
```bash
SPRING_PROFILES_ACTIVE=local ./mvnw spring-boot:run
curl -H "X-Org-Id: 1" http://127.0.0.1:8081/api/flota/vehiculo
```
Sin ese perfil toda petición responde 401. Las pruebas del adaptador JPA levantan el contexto de Spring contra la misma base y se omiten si no está disponible.

## Flujo de ramas
```
main                  solo el responsable; aquí se integra lo terminado
 ├ chore/esquema-*    sincronización del DDL oficial (se integra antes que los dominios)
 ├ dominio/vehiculo
 ├ dominio/asignacion
 ├ dominio/evento-traslado
 ├ dominio/novedad
 ├ dominio/mantenimiento
 └ dominio/...        conductor, documentos, operacion, rastreo
```
- Cada dominio tiene su rama; se trabaja de una en una, en el orden de `docs/TICKETS.md`.
- Nadie hace push ni merge a `main`: el responsable revisa la rama y la integra.
- Commits: `feat:`, `fix:`, `test:`, `docs:`, `chore:`. Versiones: tags SemVer desde `main`.

## Reglas de dominio (deben tener prueba unitaria)
1. El km de un vehículo nunca retrocede.
2. Un vehículo o un conductor no pueden estar en dos asignaciones que se crucen en el tiempo; cerrar = poner `fecha_fin`. Una moto puede estar sin conductor.
3. `estado = 'baja'` ⇔ `deleted_at` tiene valor. Estados: operativo, taller, no operativa, baja.
4. Novedad cerrada ⇔ tiene `cerrado_en`; siempre ligada a una moto. Urgencia: emergencia o rutina.
5. Cédula: 10 dígitos, única por organización.
6. Regla de mantenimiento: al menos `intervalo_km` o `intervalo_dias`.
7. La placa es única en todo el sistema.
8. La cooperativa de una moto solo cambia con el traslado que ejecuta SERLOGIN; el historial conserva la organización de su fecha.
9. Los eventos de la moto solo se agregan.

## Seguridad
- Solo datos sintéticos. Nunca datos reales (conductores, placas, ubicaciones), `.env` ni credenciales.

# flota-api

API del dominio **Flota** de SERLOGIN ERP (vehículos, conductores, asignaciones, documentos, odómetro, mantenimiento, rastreo).
Arquitectura **hexagonal**: dominio y casos de uso no dependen de la base de datos.

## Contrato
- Esquema: [docs/ESQUEMA_FLOTA.md](docs/ESQUEMA_FLOTA.md)
- DDL: `db/02_flota.sql` (copia del DDL v3.2 oficial). `db/00_base.sql` y `db/01_stubs.sql` son lo mínimo para que cargue; los stubs NO son el diseño de otros dominios.

## Base de datos local (datos sintéticos)
```bash
docker compose up -d          # Postgres en 127.0.0.1:5434, usuario flota / flota_dev
docker compose down -v        # borrar y empezar limpio
```
Conexión: `postgres://flota:flota_dev@127.0.0.1:5434/flota_dev`

## Tecnología
Java 17 · Spring Boot 4.1.1 · Maven · JDBC + PostgreSQL (igual que el backend del ERP).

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
Falla (exit 1) si `domain`/`application` importan Spring o JDBC, si el enum de categorías no coincide con el DDL, si faltan pruebas o si hay archivos sensibles. Guía de un dominio concreto: [docs/GUIA_TIPO_VEHICULO.md](docs/GUIA_TIPO_VEHICULO.md).

## Estructura sugerida
```
src/main/java/com/serlogin/api/flota/
  <dominio>/                 vehiculo, conductor, asignacion, ...
    domain/                  entidades y reglas (sin dependencias externas)
    application/             casos de uso + puertos (interfaces de repositorio)
    infrastructure/          adaptadores: controller REST, memoria y JDBC/Postgres
```
La API y la base de datos son infraestructura de cada dominio, no dominios aparte.

## Flujo de ramas
```
main                  solo el responsable; aquí se integra lo terminado
 ├ dominio/vehiculo
 ├ dominio/conductor
 ├ dominio/asignacion
 ├ dominio/documentos
 ├ dominio/operacion
 ├ dominio/mantenimiento
 └ dominio/rastreo
```
- Cada dominio tiene su rama; se trabaja de una en una, en el orden de `docs/TICKETS.md`.
- Nadie hace push ni merge a `main`: el responsable revisa la rama del dominio y la integra.
- Commits: `feat:`, `fix:`, `test:`, `docs:`, `chore:`. Versiones: tags SemVer desde `main`.

## Reglas de dominio (deben tener prueba unitaria)
1. El km de un vehículo nunca retrocede.
2. Un vehículo o un conductor no pueden estar en dos asignaciones que se crucen en el tiempo; cerrar = poner `fecha_fin`.
3. `estado = 'baja'` ⇔ `deleted_at` tiene valor.
4. Novedad cerrada ⇔ tiene `cerrado_en`; debe tener vehículo o conductor.
5. Cédula: 10 dígitos, única por organización.
6. Regla de mantenimiento: al menos `intervalo_km` o `intervalo_dias`.

## Seguridad
- Solo datos sintéticos. Nunca datos reales (conductores, placas, ubicaciones), `.env` ni credenciales.

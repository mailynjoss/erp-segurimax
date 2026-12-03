# Guía: cómo se integra todo el backend

Objetivo: que el trabajo del pasante en `flota-api` entre al sistema principal (`segurimax-erp`) sin romper nada y con el responsable al mando.

## 1. Las piezas

| Pieza | Dónde | Qué es |
|---|---|---|
| Sistema principal | repo `segurimax-erp` | Backend, frontend y DDL completo (`api-backend/`, `web-frontend/`, `backend-java/`) |
| API de flota | repo `flota-api` | Dominio flota aislado: hexagonal, BD local sintética |
| Bases de datos | `serlogin_central` y `serlogin_erp` | Central = identidad; ERP = negocio (`flota`, `inventario`, `clientes`...) |

El pasante solo ve `flota-api`. Tú integras.

## 2. Flujo de integración (por dominio)

```
dominio/vehiculo  ──(tú revisas)──►  main de flota-api  ──(tú copias)──►  segurimax-erp
```

1. **El pasante termina una rama** `dominio/<x>` y avisa. Una a la vez, en el orden de `docs/TICKETS.md`.
2. **Revisas** la rama: `git diff main..dominio/<x>` y corres sus pruebas. Criterio mínimo: reglas del dominio con prueba, nada fuera del dominio, sin datos reales, commits limpios.
3. **Integras a `main` de flota-api** (merge o squash). Solo tú.
4. **Llevas el dominio a segurimax-erp** (ver sección 3).
5. **Pruebas de integración** contra la BD real de desarrollo, no la sintética.
6. **Tag de versión** en segurimax-erp cuando un dominio queda funcionando.

## 3. Cómo se acopla el código al sistema principal

El backend definitivo del ERP es **Java con Spring Boot** (`backend-java/`: Spring Boot 4.1.1, Java 17, Maven, JDBC + PostgreSQL, paquete base `com.serlogin.api`). Cada dominio de flota llega como un paquete con la forma hexagonal:

```
com.serlogin.api.flota.<dominio>/
  domain/           entidades y reglas (no se toca al integrar)
  application/      casos de uso y puertos (no se toca)
  infrastructure/   adaptadores: controller REST, repositorio en memoria, repositorio JDBC/Postgres
```

Al llevarlo a `backend-java/src/main/java/com/serlogin/api/flota/<dominio>/` solo cambian tres cosas, todas en `infrastructure/`:

1. **Conexión a BD:** el adaptador JDBC usa el `DataSource` de Spring (`spring.datasource.*`) del backend principal. Debe apuntar a la base de negocio `serlogin_erp`; hoy `application.properties` apunta a `serlogin_central`, así que flota necesita su propia fuente de datos.
2. **Contexto de organización (RLS):** al empezar cada transacción el backend declara quién llama:
   ```sql
   SELECT set_config('app.org_id', '5', true), set_config('app.usuario_id', '42', true);
   ```
   Sin esto las políticas RLS no devuelven filas. Es lo único que el pasante no puede probar en su BD local, porque allí no hay RLS.
3. **Autenticación:** los controladores van detrás del filtro de seguridad del backend, que es quien conoce `org_id` y `usuario_id` (salen del token, nunca del cliente).

El repositorio en memoria queda solo para pruebas. Cada dominio se copia como carpeta de paquete (o `git subtree` si quieres conservar historial).

## 4. Base de datos

- El DDL oficial es `api-backend/db/ddl_completo.sql` (v3.3). `flota-api/db/00_ddl_oficial.sql` es una **copia**: si cambia el esquema, el cambio se hace primero en el repo principal y luego se copia a `flota-api`, nunca al revés.
- `00_base.sql` y `01_stubs.sql` de `flota-api` **no se llevan** al principal: ahí esas tablas ya existen de verdad.
- Los cambios de esquema van como migración nueva y numerada; nunca se edita una ya aplicada.
- Los datos sintéticos (`03_seed_sintetico.sql`) no se llevan a ningún entorno compartido.

## 5. Frontend

Cada dominio integrado habilita su pantalla en `web-frontend/src/app/(app)/flota/`. Se construye contra la API ya integrada, no contra la de `flota-api`. Orden sugerido: vehículos → conductores → asignaciones → documentos por vencer → alertas.

## 6. Orden recomendado de dominios

1. `vehiculo` → 2. `conductor` → 3. `asignacion` → 4. `documentos` → 5. `operacion` → 6. `mantenimiento` → 7. `rastreo` (Traccar).

`rastreo` va al final porque necesita un servidor Traccar real y un worker que sincronice; se integra con la carga automática de datos de `docs/PLAN_FLOTA.md`.

## 7. Lista de verificación por dominio integrado

- [ ] Reglas de dominio con prueba unitaria pasando
- [ ] Adaptador Postgres probado contra la BD real de desarrollo con RLS activo
- [ ] Rutas detrás de autenticación; `org_id` viene del token, nunca del cliente
- [ ] Sin datos reales en el repo
- [ ] Commit limpio, sin líneas de coautor
- [ ] Tag de versión y nota en el CHANGELOG

## 8. Decisiones tomadas y pendientes

Tomadas:
- Backend del ERP: **Java + Spring Boot**, en `SISTEMA INVENTARIO/backend-java`.
- `CONTROL DE ORDENES` es el panel provisional y fuente de datos, no el sistema final.

Pendientes:
1. Qué se hace con `api-backend/` (Node): su `src` ya no está en el repo (ver el historial) y con Java deja de ser necesario. `api-backend/db` (DDL, RLS, migraciones, plano) sigue siendo la fuente del esquema.
2. Dónde corre el desarrollo: servidor propio, el de producción aislado, o local (ver `infraestructura-dev/`).

# SERLOGIN ERP

ERP de **SERLOGIN S.A.S.**, empresa de movilización que pone motos y vehículos con conductor al servicio de cooperativas (como la COAC Calceta).
Cubre flota, inventario, mantenimiento, incidentes y facturación, con una organización por cliente y sus datos aislados.

La pieza que gobierna todo es la **base de datos**: guarda las reglas de negocio y de aislamiento por organización.

## Estado

| Componente | Carpeta | Estado |
|---|---|---|
| Base de datos `serlogin_erp` (v3.3) y `serlogin_central` | [`api-backend/db`](api-backend/db) | Vigente. Es la fuente de verdad. |
| API de flota | [`flota-api`](flota-api) | En construcción: Java, Spring Boot, arquitectura hexagonal. |
| Frontend web | [`web-frontend`](web-frontend) | Prototipo de inventario: Next.js 16, React 19. |
| Servidor de desarrollo | [`infraestructura-dev`](infraestructura-dev) | Gitea, Postgres y Caddy para un VPS. |
| `backend-java` | [`backend-java`](backend-java) | Esqueleto sin uso. |
| Backend Node (`api-backend/src`) | — | Retirado de este repositorio. |

## Estructura

```
.
├── api-backend/
│   ├── db/                    Base de datos: DDL, RLS, migraciones, pruebas, planos
│   └── docker-compose.yml     PostgreSQL 16 con las dos bases
├── flota-api/                 API de flota (Spring Boot, hexagonal)
├── docs/                      Documentación (empieza por docs/README.md)
├── web-frontend/              Frontend Next.js
├── backend-java/              Esqueleto Spring Boot
└── infraestructura-dev/       Servidor de desarrollo
```

## Dos bases en un mismo servidor

| Base | Contenido |
|---|---|
| `serlogin_central` | Identidad y permisos, compartidos por varios sistemas. |
| `serlogin_erp` | El negocio: flota, inventario, órdenes, incidentes, clientes y comercial. |

Las dos no se enlazan con claves foráneas: el negocio guarda una réplica mínima de organizaciones y usuarios.
Cada cooperativa ve solo sus datos, porque lo garantiza la base con Row Level Security.

## Inicio rápido

Requiere Docker y Node.js.

```bash
cd api-backend
cp .env.example .env       # definir POSTGRES_PASSWORD
docker compose up -d       # crea las dos bases con su estructura y su RLS
npm install
npm run db:probar          # comprueba las reglas de integridad
```

Los comandos de migraciones, planos y reinicio de la base están en [`api-backend/db/README.md`](api-backend/db/README.md).

## Documentación

El índice completo, con qué leer según lo que necesites, está en [`docs/README.md`](docs/README.md).

- [Base de datos explicada](docs/BASE_DE_DATOS.md)
- [Esquema de flota](docs/ESQUEMA_FLOTA.md)
- [Plano visual de la base](docs/PLANO_BD.html)
- [Historial de versiones de la base](docs/CAMBIOS_BD.md)

## Reglas de trabajo

1. **La base va primero.** Un cambio de esquema se hace en `ddl_completo.sql`, con su migración numerada, su caso en `pruebas/integridad.sql` y el plano regenerado.
2. **Un solo DDL.** `flota-api` carga el de `api-backend/db`: no hay copias. Solo el responsable lo cambia, en una rama `chore/esquema-*`.
3. **`flota-api` tiene dos casas.** Este repositorio es la fuente de todo: las dos bases (`serlogin_central` y `serlogin_erp`), los scripts, los documentos y `flota-api/`. El repositorio `flota-api` sigue vivo porque el pasante trabaja ahí; su trabajo entra aquí cuando se revisa (`git subtree pull --prefix=flota-api <repo flota-api> <rama>`), y lo del responsable se devuelve con `git subtree push`. El DDL de aquel repositorio es una copia: se actualiza desde este.
4. **Los secretos no se suben.** `.env` está ignorado; las variables se documentan en `.env.example`.
5. **No hay datos reales.** CSV, Excel y volcados están ignorados; los datos de prueba son sintéticos.

# Bases de datos

Las dos bases de SERLOGIN: `serlogin_erp` (negocio) y `serlogin_central` (identidad y permisos).
Cada una tiene su carpeta con su DDL, RLS, migraciones y pruebas. Los comandos se ejecutan desde `database/`, donde está el `package.json`.

## Contenido

| Ruta | Para qué sirve |
|---|---|
| `erp/ddl_completo.sql` | Estructura completa de `serlogin_erp`. Es la referencia del estado actual. |
| `erp/rls.sql` | Row Level Security y roles; se carga después del DDL. |
| `erp/migrations/` | Cambios numerados para bases ya creadas (`001` a `015`). |
| `erp/pruebas/integridad.sql` | Casos que comprueban que la base acepta o rechaza lo que debe. |
| `central/` | `serlogin_central`: DDL, RLS, `migraciones/` (`V` y `U`), `seeds/`, `pruebas/` y su manual. |
| `diagramas/` | Generadores del plano, del DDL detallado y de las hojas para imprimir (las dos bases). |
| `docker-compose.yml` | PostgreSQL 16 con las dos bases. |

## Base nueva

```bash
cp .env.example .env       # definir POSTGRES_PASSWORD
docker compose up -d
```

El contenedor `serlogin_db` crea las dos bases y carga sus DDL y RLS.
Esos scripts corren solo la primera vez que se crea el volumen.

Para empezar de cero (**borra los datos**):

```bash
docker compose down -v && docker compose up -d
```

## Base ya creada

| Base | Comando | Qué hace |
|---|---|---|
| `serlogin_erp` | `npm run migrate` | Aplica las migraciones pendientes y las anota en `public.migration_log`. |
| `serlogin_central` | `npm run migrar:central` | Aplica las pendientes de `central/migraciones/`. |
| `serlogin_central` | `npm run migrar:central:estado` | Muestra cuáles están aplicadas, pendientes o modificadas. |
| `serlogin_central` | `npm run migrar:central:revertir` | Deshace la última con su archivo `U`. |

## Pruebas

```bash
npm run db:probar
```

Corre las pruebas de las dos bases dentro de una transacción que se deshace: no deja datos.
Termina con error si algún caso falla.

## Planos y documentos generados

Leen la base que está corriendo y necesitan Edge o Chrome instalado.

| Comando | Genera |
|---|---|
| `npm run plano` | `docs/PLANO_BD.html` y la referencia de tablas de `docs/CONTEXTO_BD_IA.md` |
| `npm run plano:word` | `docs/PLANO_BD.docx` y `docs/PLANO_BD.png` |
| `npm run plano:hojas` | `docs/PLANO_BD_HOJAS.html` y `.pdf`, en hojas A4 |
| `npm run ddl:detallado` | `docs/DDL_DETALLADO.html` y `.pdf` |

Para `serlogin_central` se usan las variantes `:central`.

## Cómo cambiar la base

1. Cambiar `erp/ddl_completo.sql` y escribir la migración con el siguiente número en `erp/migrations/`.
2. Agregar en `erp/pruebas/integridad.sql` el caso que demuestra el cambio.
3. Anotar el porqué en `diagramas/notas.js`.
4. Regenerar el plano y los documentos.
5. Registrar el cambio en [`docs/CAMBIOS_BD.md`](../docs/CAMBIOS_BD.md).

## Conexión

| Rol | Uso |
|---|---|
| `serlogin_app` | El backend. No es superusuario, así que respeta RLS. |
| `postgres` | Administración, migraciones y pruebas. Se salta RLS. |

Las variables están en `.env.example`. Las claves reales no se escriben en el repositorio.

# Ramas y PR

## Regla corta

- `main` es la rama estable. Nada entra directo: todo llega por un PR revisado.
- Cada trabajo va en **una rama corta con un solo PR**. Al fusionarlo, la rama se borra (GitHub lo hace solo).
- Una rama fusionada **no se reutiliza**. El siguiente trabajo abre una rama nueva desde `main` al día.

## Nombres

| Prefijo | Para qué | Ejemplo |
|---|---|---|
| `feat/<area>-<tema>` | Funcionalidad nueva | `feat/erp-api-conductor` |
| `fix/<area>-<tema>` | Corrección | `fix/flota-placa-duplicada` |
| `docs/<tema>` | Solo documentación | `docs/manual-central` |
| `chore/esquema-<version>` | Cambio del DDL (solo el responsable) | `chore/esquema-v3.4` |
| `dominio/<nombre>` | Dominio de `flota-api` (pasante, en su repositorio) | `dominio/asignacion` |

Minúsculas, palabras separadas por guion, sin tildes ni espacios.

## Flujo

```bash
git checkout main && git pull
git checkout -b feat/erp-api-conductor
# ... commits ...
git push -u origin feat/erp-api-conductor
# abrir el PR hacia main; al fusionarlo, la rama se borra
```

Si `main` avanzó mientras trabajabas: `git merge origin/main` en tu rama (no reescribas historia ya subida).

## Antes de fusionar

1. Las pruebas pasan (`npm run db:probar`, `./mvnw test` en la API que cambió).
2. Si cambia el esquema: migración numerada, caso en `database/erp/pruebas/integridad.sql` y plano regenerado.
3. Sin secretos ni datos reales.

`main` no tiene protección en GitHub (el plan gratuito no la ofrece en repositorios privados): la regla depende del equipo.

# Guía: dominio `tipo_vehiculo`

Rama: `dominio/tipo-vehiculo` (parte de `dominio/vehiculo`).
Validación: `./scripts/validar.sh` (ver §6).

## 1. Qué es y por qué es distinto a `vehiculo`

`flota.tipo_vehiculo` es un **catálogo global**: moto, auto, camioneta, camión, bus, otro. Lo comparten todas las organizaciones.

- **No tiene `org_id`.** `vehiculo` sí. No lo agregues por costumbre: un tipo "Moto" es el mismo para todas las cooperativas.
- Lo usan `flota.vehiculo.tipo_vehiculo_id` (obligatorio) y `flota.regla_mantenimiento.tipo_vehiculo_id` (opcional: una regla por tipo sustituye a la general).
- Por eso **desactivar** un tipo no es un detalle: ver decisión D1.

## 2. Contrato (no se modifica: `../../database/erp/ddl_completo.sql`)

| Columna | Tipo | Restricción |
|---|---|---|
| `tipo_vehiculo_id` | bigint | PK, la genera la base |
| `codigo` | text | obligatorio, **único** en toda la tabla |
| `nombre` | text | obligatorio |
| `categoria` | text | obligatoria; solo `moto`, `auto`, `camioneta`, `camion`, `bus`, `otro` |
| `activo` | boolean | por defecto `true` |

Datos de ejemplo: el propio DDL siembra `moto`, `auto`, `camioneta`, `camion` y `bus`. El código va en minúsculas, como en el catálogo oficial.

Ojo: la categoría es `camion` **sin tilde**.

## 3. Dónde va el código

Sigue la estructura que ya usa `vehiculo`:

```
src/main/java/com/serlogin/api/flota/
  shared/domain/catalog/vehiculo/
      EstadoVehiculo.java            (ya existe)
      CategoriaVehiculo.java         ← nuevo: enum con las 6 categorías
  tipovehiculo/
      domain/          TipoVehiculo.java
      application/     TipoVehiculoRepository.java (puerto) + casos de uso
      infrastructure/  adaptador en memoria (primero)
src/test/java/.../tipovehiculo/domain/TipoVehiculoTest.java
```

Reglas de dependencia (el validador las comprueba):
- `domain/` y `application/` **no** importan Spring, JDBC, Jakarta ni nada de `infrastructure/`.
- `domain/` no importa de `application/`.

La API REST y Postgres **no entran en este ticket**: son infraestructura y van después.

## 4. Reglas del dominio y la prueba que las demuestra

Una regla no está lista hasta que tiene su prueba. Nombres sugeridos, en el estilo de `VehiculoTest`:

| # | Regla | Prueba |
|---|---|---|
| R1 | El código es obligatorio (no nulo, no vacío, no solo espacios) | `crear_sin_codigo_lanza_error`, `crear_con_codigo_en_blanco_lanza_error` |
| R2 | El código se normaliza: sin espacios en los extremos y en minúsculas (como el catálogo oficial) | `crear_normaliza_codigo_a_minusculas_sin_espacios` |
| R3 | El nombre es obligatorio | `crear_sin_nombre_lanza_error` |
| R4 | La categoría es obligatoria | `crear_sin_categoria_lanza_error` |
| R5 | La categoría solo puede ser una de las 6 del DDL; se puede obtener desde texto sin distinguir mayúsculas (`"Moto"` → `MOTO`) y un valor desconocido falla | `categoria_desde_texto_valido`, `categoria_desde_texto_desconocido_lanza_error` |
| R6 | Un tipo nuevo nace activo | `crear_con_datos_validos_nace_activo` |
| R7 | Se puede desactivar y volver a activar; desactivar uno ya inactivo, o activar uno ya activo, falla (400), igual que Agencia y Vehículo | `desactivar_marca_inactivo`, `activar_marca_activo`, `desactivar_un_tipo_ya_inactivo_lanza_error`, `activar_un_tipo_ya_activo_lanza_error` |
| R8 | El código es único (esta es de **casos de uso**: necesita el repositorio) | `crear_con_codigo_repetido_lanza_error`, en una prueba de application |

R1 a R7 son del dominio y van en `TipoVehiculoTest` (el validador pide **al menos 8 pruebas** ahí). R8 va en su propia prueba de aplicación.

## 5. Orden de trabajo (de a una cosa por commit)

1. `CategoriaVehiculo` (enum) + sus pruebas R5. Primero, porque el validador ya lo compara con el DDL.
2. `TipoVehiculo.crear(codigo, nombre, categoria)` con R1–R4 y R6. Escribe la prueba, ve que falla, haz que pase.
3. `desactivar()` y `activar()` (R7).
4. Puerto `TipoVehiculoRepository`: `guardar`, `buscarPorCodigo`, `listar`.
5. Casos de uso: `CrearTipoVehiculo` (aplica R8), `DesactivarTipoVehiculo`, `ListarTiposVehiculo`.
6. Adaptador en memoria del repositorio, que cumpla el mismo contrato que tendrá el de Postgres.
7. Corre `./scripts/validar.sh`; todo en verde.

Commits cortos con prefijo: `feat:`, `test:`, `refactor:`. Sin líneas de coautor.

## 6. Cómo validar

```bash
./scripts/validar.sh               # compila, corre pruebas y revisa reglas
./scripts/validar.sh --sin-tests   # solo revisiones rápidas (sin Maven)
```

Revisa cinco cosas:

| Comprobación | Pasa cuando |
|---|---|
| 1. Compilación y pruebas | `mvnw test` termina bien |
| 2. Arquitectura | `domain` y `application` no importan Spring, JDBC ni `infrastructure` |
| 3. Contrato con el DDL | `CategoriaVehiculo` tiene **exactamente** las categorías del `CHECK` de `tipo_vehiculo` |
| 4. Pruebas | existe `TipoVehiculoTest` con 8 pruebas o más |
| 5. Higiene | sin coautor en los commits, sin `.env`/CSV/Excel versionados, `../../database/erp/ddl_completo.sql` intacto |

Resultado: `FALLA` (exit 1) = no integrar; `PENDIENTE` = falta construir algo; todo `OK` = listo.

**Qué no cubre:** el validador no sabe si tus reglas son *correctas*, solo que existen pruebas y que el código cumple la estructura. Revisa tú que cada prueba falle cuando rompes la regla (comenta la validación y comprueba que la prueba se pone en rojo).

Las constantes del enum deben llamarse como el valor del DDL en mayúsculas (`MOTO` ↔ `'moto'`). Si añades valor asociado, `MOTO("moto")` también se lee bien.

## 7. Decisiones abiertas (resuélvelas y anótalo en el commit)

- **D1 — Desactivar un tipo en uso.** El DDL no lo impide. Propuesta: se puede desactivar; lo que no debe poder es **registrar un vehículo nuevo** con un tipo inactivo. Esa comprobación vive en el caso de uso de `vehiculo` (consulta el puerto de `tipovehiculo`), no dentro de `Vehiculo`. Es un ticket aparte; aquí solo deja `estaActivo()` listo.
- **D2 — Dónde vive `CategoriaVehiculo`.** Propuesta: `shared/domain/catalog/vehiculo`, junto a `EstadoVehiculo`, porque `vehiculo` también podría necesitarla. Si decides ponerla dentro de `tipovehiculo/domain`, el validador igual la encuentra.
- **D3 — Borrado.** No hay borrar tipos: se desactivan (los vehículos y reglas los referencian).

## 8. Antes de integrar a `main`

- [ ] `./scripts/validar.sh` sin `FALLA` ni `PENDIENTE`
- [ ] R1–R8 con prueba
- [ ] Sin cambios en `db/` ni en el DDL
- [ ] `main` todavía no tiene `vehiculo`: integra primero `dominio/vehiculo`, o esta rama entrará con sus commits
- [ ] Integración la hace el responsable (`git merge --no-ff dominio/tipo-vehiculo` o Pull Request)

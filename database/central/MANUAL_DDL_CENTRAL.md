# Manual del DDL de CENTRAL (`serlogin_central`)

Guía para estudiar la base. Fuente: `ddl_central.sql` (estructura) + `rls_central.sql` (permisos, RLS y funciones de login).
Motor: PostgreSQL 15+. Verificado: ejecutar `V001…V007` produce exactamente la misma estructura que `ddl_central.sql` + `rls_central.sql` (solo difiere el orden de columnas).

---

## 1. Idea general

CENTRAL es la base **compartida de identidad y permisos** (ERP, GPS, panel de auditoría…). Responde dos preguntas: **¿quién eres?** y **¿qué puedes hacer?**. Nada del negocio vive aquí.

Reglas que gobiernan todo el diseño:

| Regla | Dónde se ve |
|---|---|
| Las apps **no leen** esta base: hablan con la API de CENTRAL o usan tokens. Solo el rol `central_api` entra. | `rls_central.sql` |
| Permisos = contrato estable `recurso:acción` (ej. `compras:leer`). El código nunca cambia. | trigger `permiso_contrato` |
| Baja lógica: nada se borra, se cambia el estado / `deleted_at`. | `trg_*_baja`, REVOKE DELETE |
| Asignaciones con vigencia (`vigente_desde/hasta`): se **cierran**, no se borran. | `usuario_rol`, `rol_permiso` |
| Todo cambio sensible queda en `audit_log` (sin secretos). | `trg_auditar` |
| El `uuid` es el id público que ve la API; el `bigint` es interno. | columna `uuid` |
| Entre bases no hay FK: cada sistema replica `organizacion`/`usuario` en su esquema `registry`. | `app.replica_*` |

Esquemas: `central` (identidad, catálogo, permisos), `oauth` (tokens, sesiones, clientes), `app` (funciones/contexto), `public` (solo `trg_set_updated_at`).

---

## 2. Contexto de la petición (cómo sabe la base «quién llama»)

Por transacción, el backend hace:

```sql
SELECT set_config('app.org_id','5',true), set_config('app.usuario_id','42',true);
```

Funciones que lo leen: `app.org_actual()`, `app.usuario_actual()`, `app.es_plataforma()` (true si la org del contexto es tipo `serlogin` activa). RLS y triggers de separación de funciones dependen de esto. Fuera de una petición (seeds, migraciones) ambos son `NULL`.

---

## 3. Mapa de tablas

```
organizacion ─┬─< usuario >─ persona ─┬─ credencial (1:1) ─< credencial_historial
              │      │                ├─< token_accion
              │      │                ├─< factor_mfa (1 activo) , mfa_codigo_recuperacion
              │      │                └─< oauth.sesion
              │      ├─< usuario_rol >─ rol ─< rol_permiso >─ permiso
              │      ├─< dispositivo
              │      └─< usuario_evento (bitácora)
aplicacion ─┬─< aplicacion_version     permiso ─ accion ─ modulo (módulo / submódulo)
            ├─< catalogo_version
            ├─< modulo, rol
            └─< oauth.credencial_cliente (1 por entorno) ─< codigo_autorizacion, refresh_token
```

### 3.1 Identidad (`central`)

| Tabla | Qué es | Puntos clave |
|---|---|---|
| `organizacion` | Cooperativa/empresa. `tipo`: `serlogin`, `segurimax`, `cliente`. | `slug` y `ruc` únicos **solo entre activas** (índices parciales); la baja libera ambos. |
| `persona` | Ser humano único en todo el sistema. | Único por (`tipo_documento`,`documento`) y por `email`. Cambiar el email borra `email_verificado_en` (trigger). |
| `usuario` | **Cuenta** = persona + organización. | Única (`persona_id`,`org_id`). `tokens_validos_desde`: las apps rechazan tokens emitidos antes. `empleado_id` = gancho RRHH. |
| `credencial` | Contraseña (huella) **por persona**, sirve en todas sus cuentas. | `intentos_fallidos`, `bloqueada_hasta`, `debe_cambiar`, `cambiada_en`. Solo se cambia vía funciones `app.*`. |
| `credencial_historial` | Huellas anteriores para no repetir contraseñas. | La API compara; la base no conoce la clave. |
| `token_accion` | Enlaces de un solo uso por correo. Tipos en `cat_tipo_token_accion`: `recuperacion`, `verificacion_email`, `invitacion`. | Vida máx. 24 h (CHECK); guarda solo `valor_hash`; uno nuevo anula el anterior. |
| `factor_mfa` | TOTP. Secreto cifrado por la API. | Un solo factor activo por persona (índice parcial); `ultimo_paso` evita reusar un código. |
| `mfa_codigo_recuperacion` | Códigos de respaldo (hash, un solo uso). | |
| `dispositivo` | Push tokens (ios/android/web) del usuario. | Se desactivan al dar de baja al usuario. |
| `mapeo_usuario_legado` | Puente desde sistemas anteriores (`pendiente/migrado/duplicado/huerfano`). | `migrado`/`duplicado` ⇔ tiene `persona_id`. |

### 3.2 Aplicaciones y catálogo de permisos (`central`)

| Tabla | Qué es | Puntos clave |
|---|---|---|
| `cat_*` (tipo_aplicacion, criticidad, estado_aplicacion, entorno, estado_version, tipo_evento, tipo_token_accion) | Catálogos paramétricos: `codigo` PK + `nombre` + `orden` + `activo`. | Reemplazan textos libres; lectura para todos, escritura solo plataforma. |
| `aplicacion` | Cada sistema que usa CENTRAL. | `codigo` `^[a-z][a-z0-9-]*$`; responsable y contacto técnico obligatorios; `version_minima_id` + `actualizacion_obligatoria`. Baja **definitiva** (no se reactiva). |
| `aplicacion_version` | Versión `mayor.menor.parche` (columna generada `version`). | Estado `vigente/obsoleta/bloqueada`; no se borran. |
| `catalogo_version` | Número de versión del catálogo de permisos y su fecha. | Qué tenía cada versión sale de la vigencia de los permisos. |
| `modulo` | Módulo o submódulo (2 niveles). | Código `inventario` o `inventario.compras`; tiene padre ⇔ el código lleva punto. Código **inmutable**. Un módulo con acciones no admite submódulos. |
| `accion` | Verbo dentro de un módulo hoja (`leer`, `crear`…). | Solo en módulos sin submódulos (`trg_accion_hoja`). |
| `permiso` | `modulo:accion`. | Código debe ser exactamente `módulo:acción`; FK compuesta `fk_permiso_accion` impide acción de otro módulo; `app_id` lo pone el trigger; no se borra: `vigente_hasta`. Descripción obligatoria. |
| `rol` | Conjunto de permisos **de una aplicación**. | `org_id NULL` = rol global. Único (`org_id`,`app_id`,`nombre`) con `NULLS NOT DISTINCT`. |
| `rol_permiso` | Qué permisos tiene un rol. | FKs compuestas por `app_id`: rol y permiso deben ser de la **misma aplicación**. Una vigente por par. |
| `usuario_rol` | Qué roles tiene un usuario. | Vigencia + `otorgado_por`. Una vigente por par. |
| `parametro_config` | Parámetros por organización (o globales con `org_id NULL`). | `central.parametro_valido` impone límites: token acceso 5–15 min, refresh 1–90 días, caché permisos 0–300 s, intentos 3–10, bloqueo 1–1440 min, largo clave 8–128, historial 0–24, sesión 1–720 h. |

### 3.3 Bitácoras

- `usuario_evento`: sesiones y seguridad (login, fallido, logout, bloqueo, mfa…). `tipo` sale de `cat_tipo_evento`; guarda `app_id`, `sesion_id`, ip, user-agent. **Solo se escribe con `app.evento_registrar`** (la API no tiene INSERT directo).
- `audit_log`: antes/después (JSONB) de cambios en tablas sensibles. Lo escriben solo los triggers `auditar`. Excluye secretos (`hash_password`, `secreto_cifrado`, `valor_hash`, `codigo_hash`, `clave_privada_cifrada`…) y no registra «ruido» (`updated_at`, contadores de intentos, `ultimo_paso`).

### 3.4 OAuth (`oauth`)

| Tabla | Qué es | Puntos clave |
|---|---|---|
| `credencial_cliente` | Una por **aplicación + entorno** (`desarrollo/pruebas/produccion`). | `client_id` único; `confidencial` ⇔ tiene `client_secret_hash`; público (móvil/escritorio) solo si `tipo='aplicacion'`; `tipo='servicio'` solo `client_credentials` y sin redirect; `redirect_uris` solo HTTPS, comparadas exactas, no repetibles entre entornos; `version_desplegada_id`. |
| `sesion` | Sesión SSO (la cookie). | Máx. 30 días; `mfa_verificado_en`; al revocarla se revocan sus refresh tokens (trigger). |
| `codigo_autorizacion` | Código del flujo authorization-code. | Vida ≤ 10 min, un solo uso, **PKCE S256 obligatorio**, nace de una sesión, solo huella. |
| `refresh_token` | Tokens rotativos. | `familia_id`, `usado_en`, `reemplazado_por`; reusar uno ya usado revoca toda la familia. |
| `token_revocado` | Lista de revocación de access tokens por `jti`. | |
| `clave_firma` | Claves JWT (`ES256`/`RS256`) para el JWKS. | Una sola `activa` (índice único); `retirada` sigue publicándose; `revocada` no. Privada cifrada; sin acceso directo para `central_api`. |

---

## 4. Flujos importantes (cómo encaja todo)

**Login**: `app.login_buscar(email)` (única consulta antes de saber la org) → verifica la clave en la API → `app.login_fallido` / `app.login_exitoso` (cuentan intentos y bloquean) → se crea `oauth.sesion` → se pide código con `code_challenge` PKCE → `oauth.codigo_canjear` (devuelve texto: `ok`, `usado`, `vencido`, `redirect_distinta`, `pkce_invalido`, `sesion_inactiva`…; solo gasta el código si es `ok`) → emite access token (firmado con `app.clave_firma_activa`) + refresh.

**Renovar**: `oauth.rotar_refresh` entrega uno nuevo y marca el viejo como usado; si llega uno ya usado (`reutilizado`) revoca la familia entera.

**Cambiar contraseña**: `app.clave_cambiar` en una sola operación guarda la anterior en historial, pone la nueva, limpia intentos, cierra sesiones SSO, revoca refresh tokens y sube `tokens_validos_desde`.

**Baja**:
- Usuario inactivo/borrado → `trg_usuario_baja`: revoca refresh tokens, desactiva dispositivos, corta access tokens.
- Persona dada de baja → `trg_persona_baja`: todas sus cuentas pasan a `inactivo` y su credencial se desactiva.
- Aplicación en `baja` → `trg_aplicacion_baja`: revoca las credenciales de todos los entornos. No se reactiva.
- Credencial de cliente revocada → revoca sus refresh tokens.

**Alta de persona en una organización**: `central.persona_asegurar` busca por documento; la crea si no existe; devuelve `NULL` si el documento existe con **otro correo** (una org no puede enlazar a quien no conoce).

**Versiones de app**: `app.version_evaluar(app, mayor, menor, parche)` → `bloqueada`, `actualizar_obligatorio`, `actualizar_sugerido`, `ok`, `desconocida`.

---

## 5. Seguridad: separación de funciones

- `trg_sin_autoasignacion`: nadie altera sus **propios roles**.
- `trg_sin_autopermiso`: nadie cambia los permisos de un rol que **él mismo tiene**.
- En `usuario_rol`/`rol_permiso` la API solo puede cambiar `vigente_hasta` (cerrar), no reasignar.
- El rol `central_api` no puede UPDATE/DELETE en `audit_log` ni `usuario_evento`, ni INSERT directo en ellas, ni UPDATE en `credencial`, ni tocar `clave_firma`.

## 6. RLS (`rls_central.sql`)

Todas las tablas con `ENABLE` + `FORCE ROW LEVEL SECURITY`.

| Tabla(s) | Regla |
|---|---|
| `organizacion` | Cada org lee la suya; solo plataforma escribe (si pudiera, cambiaría `tipo` a `serlogin` y vería todo). |
| `usuario`, `usuario_rol` | Aislamiento por organización. |
| `persona` | Se ve a quien tiene cuenta en tu org; alta solo plataforma (orgs usan `persona_asegurar`); cambia la propia persona o plataforma. |
| `credencial`, `factor_mfa`, `mfa_codigo_recuperacion`, `oauth.sesion` | Solo la propia persona o la plataforma. |
| `cat_*` | Todos leen, plataforma escribe. |
| `rol`, `parametro_config` | Se ven globales + propios; se escriben solo los propios. |
| Hijas del usuario (dispositivo, refresh_token…) | Visibles si el usuario padre es visible. |
| `aplicacion`, `aplicacion_version`, `credencial_cliente`, `mapeo_usuario_legado` | Solo plataforma. |
| `audit_log`, `usuario_evento` | Lectura por org; escritura solo por triggers / `app.evento_registrar`. |

Las funciones `SECURITY DEFINER` (con `search_path` fijo) son la «puerta» para lo que RLS bloquearía: login, sesiones, claves de firma, canje de códigos, rotación de refresh. `REVOKE … FROM PUBLIC` + `GRANT EXECUTE … TO central_api`.

## 7. Vistas (todas `security_invoker`: cada quien ve lo que su RLS permite)

| Vista | Para qué |
|---|---|
| `v_permiso_usuario` | **Permisos efectivos** hoy: usuario → roles vigentes/activos → permisos vigentes, solo usuarios y orgs activas. Con `app_id` para emitir tokens con permisos de su propia app. |
| `v_permiso_historial` | Qué permiso tuvo un usuario, por qué rol, entre qué fechas y quién lo otorgó («¿qué podía el 5 de marzo?»). |
| `v_catalogo_permiso` | Permisos de cada versión del catálogo (para comparar versiones). |
| `v_modulo_arbol` | Módulos/submódulos con conteo de permisos. |
| `v_catalogo_aplicaciones` | Apps con tipo, criticidad, responsable, entornos activos y nº de módulos. |
| `v_revision_accesos` | Revisión periódica: roles, último login, días sin ingresar, MFA activo. |

## 8. Funciones — referencia rápida

| Función | Uso |
|---|---|
| `app.org_actual / usuario_actual / es_plataforma` | Contexto de la petición |
| `app.login_buscar(email)` | Cuentas activas de una persona (antes de conocer la org) |
| `app.login_fallido / login_exitoso(persona)` | Contar intentos / bloquear / limpiar |
| `app.clave_cambiar / clave_historial` | Cambio de clave e historial |
| `app.token_accion_crear / _canjear` | Enlaces por correo |
| `app.mfa_activa(persona)` | ¿Tiene segundo factor confirmado? |
| `app.evento_registrar(...)` | Única vía a la bitácora de sesión |
| `app.sesion_buscar(uuid)` | Sesión SSO válida por cookie |
| `app.cliente_oauth_buscar(client_id)` | Datos del cliente OAuth |
| `app.refresh_buscar(cliente, hash)` | Consulta de refresh token |
| `app.clave_firma_activa / _publicas / _rotar` | Firma de JWT y JWKS |
| `app.version_evaluar(...)` | Política de versiones |
| `app.replica_organizacion / replica_usuario` | Datos mínimos para `registry` de otros sistemas |
| `oauth.codigo_canjear / rotar_refresh / pkce_s256 / redirect_uris_validas` | Núcleo OAuth |
| `central.persona_asegurar / parametro_valido` | Alta segura de persona / límites de parámetros |

## 9. Cómo se mantiene

- Base nueva: `npm run migrar:central` (aplica `V001…V010`), luego `npm run seed:central`. `V010` no cambia la estructura: agrega los permisos de cooperativas, agencias y traslados y los roles globales **Solo lectura** y **Editor** (el seed ya los trae; en una base con datos se aplica con `migrar:central`; su reversa `U010` los quita).
- `migrar.js`: `estado`, `subir [--hasta N]`, `revertir [--cantidad N]`. Guarda la huella de cada migración aplicada; si un archivo aplicado se edita, se detiene. Toda `V` tiene su `U`.
- Regla: **un archivo aplicado no se edita**. Un cambio nuevo = `V008` + `U008`, y se actualiza `ddl_central.sql`/`rls_central.sql` para que sigan reflejando el estado final.
- Verificación de equivalencia (la que se hizo): cargar `V001…V007` en una base y `ddl+rls` en otra, `pg_dump -s` de ambas y comparar.

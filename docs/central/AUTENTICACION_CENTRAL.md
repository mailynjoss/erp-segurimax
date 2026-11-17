# Autenticación de CENTRAL — cómo usa la base el backend

**Decisión (A):** autenticación propia, con el control en SERLOGIN. OAuth 2.0 / OpenID Connect escrito sobre las tablas de `serlogin_central`,
y para lo delicado, librerías probadas en vez de código propio:

| Qué | Librería (Node) |
|---|---|
| Hash de contraseñas | `argon2` (argon2id). Las huellas bcrypt existentes siguen valiendo y se actualizan al entrar. |
| Firmar y verificar tokens, JWKS | `jose` |
| Segundo factor (TOTP) | `otplib` |

**Alcance a propósito pequeño:** solo *authorization code + PKCE (S256)*, *refresh token con rotación* y *client_credentials* para cuentas de servicio.
Sin `implicit` ni `password`. Los puntos de entrada son los estándar (`/authorize`, `/token`, `/.well-known/jwks.json`, descubrimiento OIDC), así las
aplicaciones dependen solo de OIDC y, si algún día se cambia de proveedor, no se reescriben.

La API se conecta con el rol `central_api` y, en cada petición de una organización, fija el contexto con
`set_config('app.org_id', …, true)` y `set_config('app.usuario_id', …, true)`. Las funciones `app.*` son las únicas que se usan **antes** de conocer ese
contexto (el login) o que tocan tablas selladas.

## Paso a paso: qué se llama en cada momento

### 1. Alta de una persona / invitación
1. `central.persona_asegurar(tipo_doc, documento, nombres, email)` → `persona_id` (vacío si el documento ya existe con otro correo).
2. Crear la cuenta (`central.usuario`) en la organización y asignar roles (`usuario_rol`).
3. `app.token_accion_crear(persona, 'invitacion', huella, vence)` → se manda el enlace por correo. Vive hasta 24 h.
4. La persona abre el enlace: `app.token_accion_canjear('invitacion', huella)` → `persona_id`; elige contraseña →
   `app.clave_cambiar(persona, huella_nueva)`.

### 2. Inicio de sesión (formulario de CENTRAL)
1. `app.login_buscar(email)` → una fila por organización con cuenta activa: `usuario_id, org_id, persona_id, hash_password, estado, debe_cambiar, bloqueada_hasta`.
2. Si `bloqueada_hasta` no es nula → responder con el **mismo** mensaje que una contraseña mala (no revelar si la cuenta existe ni si está bloqueada).
3. Verificar la contraseña con `argon2` contra `hash_password`.
   - Falla → `app.login_fallido(persona_id)` (cuenta el intento y bloquea al llegar a `login_intentos_max`) y `app.evento_registrar('login_fallido', usuario, app)`.
   - Acierta → `app.login_exitoso(persona_id)`.
4. Si `debe_cambiar` → obligar a cambiarla ya: comparar la nueva contra `app.clave_historial(persona, clave_historial)` (la base no puede, no conoce la
   contraseña), exigir `clave_largo_minimo` y llamar `app.clave_cambiar(persona, huella, false)`.
5. Si la persona tiene segundo factor (`app.mfa_activa(persona)`): pedir el código TOTP. Bajo su contexto (`app.usuario_id` = la cuenta elegida) leer su
   `central.factor_mfa`, descifrar el secreto, verificar con `otplib` y **anti-replay**:
   `UPDATE central.factor_mfa SET ultimo_paso = $paso WHERE persona_id = $p AND activo AND (ultimo_paso IS NULL OR ultimo_paso < $paso)` — si no actualiza
   ninguna fila, el código ya se usó. Un código de respaldo se gasta con `UPDATE central.mfa_codigo_recuperacion SET usado_en = now() WHERE … AND usado_en IS NULL`.
   Un código malo cuenta como intento fallido (`app.login_fallido`) y registra `mfa_fallido`.
6. Crear la sesión: `INSERT INTO oauth.sesion (persona_id, ip, user_agent, expira_en, mfa_verificado_en)` con `expira_en = now() + sesion_horas`. El `sesion_id`
   va en una cookie `HttpOnly; Secure; SameSite=Lax`. Registrar el evento `login` con `app.evento_registrar('login', usuario, app, sesion_id, ip, user_agent)`.

### 3. Autorizar (`GET /authorize`)
1. `app.cliente_oauth_buscar(client_id)` → `cliente_id, app_id, entorno, confidencial, client_secret_hash, grant_types, scopes, estado, redirect_uris`.
   Rechazar si no está `activo` o si la `redirect_uri` pedida **no es idéntica** a una registrada.
2. `app.sesion_buscar(sesion_id de la cookie)` → persona. Si no devuelve nada, mandar al formulario de login.
3. Exigir `code_challenge` y `code_challenge_method = S256` (sin eso, error). Elegir la cuenta (organización) si la persona tiene varias.
4. `INSERT INTO oauth.codigo_autorizacion (cliente_id, usuario_id, codigo_hash, redirect_uri, scopes, code_challenge, sesion_id, expira_en)` — solo la huella del
   código, vida máxima 10 minutos. Devolver `code` y `state` a la `redirect_uri`.

### 4. Token (`POST /token`)
- **authorization_code:** `oauth.codigo_canjear(cliente_id, huella_del_code, redirect_uri, code_verifier)` → `resultado` (`ok`, `usado`, `vencido`, `redirect_distinta`,
  `cliente_inactivo`, `redirect_no_registrada`, `pkce_invalido`, `sesion_inactiva`, `usuario_inactivo`, `organizacion_inactiva`, `invalido`), `usuario`,
  `organizacion`, `scopes_otorgados`, `sesion`. Un cliente **confidencial** además debe presentar su secreto (verificar contra `client_secret_hash`); uno **público**
  (móvil, escritorio) se apoya solo en PKCE.
- **refresh_token:** `oauth.rotar_refresh(cliente_id, huella_del_refresh, huella_nueva, vence)` → `resultado` (`ok`, `reutilizado` = se revoca toda la familia,
  `revocado`, `vencido`, `cliente_inactivo`, `sesion_inactiva`, `usuario_inactivo`, `organizacion_inactiva`, `invalido`), `token_nuevo`, `usuario`, `organizacion`.
- **client_credentials:** solo cuentas de servicio (`tipo = 'servicio'`, siempre confidenciales).
- **Access token (JWT):** firmar con la clave de `app.clave_firma_activa()` (la privada viene cifrada; la API la descifra). `kid` en el encabezado. Claims:
  `sub` = `usuario.uuid` (nunca el número secuencial), `org`, `jti`, `iat`, `exp` (`token_acceso_minutos`: 5 a 15), y los permisos de **esa** aplicación
  (`central.v_permiso_usuario` filtrado por `app_id`). Las aplicaciones rechazan los tokens emitidos antes de `usuario.tokens_validos_desde`.
- Registrar `renovacion` en la bitácora al rotar.

### 5. Cerrar sesión
`UPDATE oauth.sesion SET revocada_en = now() WHERE sesion_id = …` — un trigger revoca todos los refresh tokens de esa sesión. Registrar `logout`.
Cambiar la contraseña (`app.clave_cambiar`) cierra solas **todas** las sesiones y refresh tokens de la persona.

### 6. Claves de firma
- Publicar `GET /.well-known/jwks.json` con `app.clave_firma_publicas()` (la activa y las retiradas).
- Rotar (cada cierto tiempo o ante sospecha): generar el par con `jose`, cifrar la privada y llamar `app.clave_firma_rotar(kid, 'ES256', publica, privada_cifrada)`.
  La anterior queda `retirada` (sigue publicándose mientras haya tokens suyos vivos); cuando ya no haya, `UPDATE oauth.clave_firma SET estado = 'revocada'`.

### 7. Recuperar contraseña y verificar correo
`app.token_accion_crear(persona, 'recuperacion' | 'verificacion_email', huella, vence)` → correo → `app.token_accion_canjear(tipo, huella)`.
Responder igual exista o no el correo. La verificación de correo se anota sola (`persona.email_verificado_en`) si el correo no cambió desde que se mandó.

### 8. Segundo factor: alta
Bajo el contexto de la persona: `INSERT INTO central.factor_mfa (persona_id, secreto_cifrado)` (sin confirmar) → mostrar QR → pedir un código →
`UPDATE … SET confirmado_en = now(), ultimo_paso = $paso` → generar códigos de respaldo (solo su huella en `mfa_codigo_recuperacion`) → eventos `mfa_activado` / `mfa_desactivado`.

## Parámetros (`central.parametro_config`, la base les pone límites)
| Clave | Por defecto | Límites |
|---|---|---|
| `token_acceso_minutos` | 10 | 5 – 15 |
| `refresh_dias` | 30 | 1 – 90 |
| `cache_permisos_segundos` | 60 | 0 – 300 |
| `login_intentos_max` | 5 | 3 – 10 |
| `login_bloqueo_minutos` | 15 | 1 – 1440 |
| `clave_largo_minimo` | 10 | 8 – 128 |
| `clave_historial` | 5 | 0 – 24 |
| `sesion_horas` | 12 | 1 – 720 |

## Lo que la base NO hace (queda para el backend y el despliegue)
- **Verificar contraseñas y códigos TOTP**, firmar tokens, cifrar el secreto del TOTP y la clave privada: la base solo guarda lo cifrado. Las claves de cifrado van en un
  gestor de secretos o variable de entorno, **nunca** en la base ni en el repositorio.
- **Límite de peticiones** por IP y por cuenta (además del bloqueo por intentos), CAPTCHA si hace falta, cabeceras de seguridad, HTTPS obligatorio.
- **Mensajes uniformes** (no revelar si un correo existe o está bloqueado) y tiempos de respuesta parecidos.
- **Reloj sincronizado** (TOTP y vencimientos).
- **El dueño de las funciones debe ser superusuario o tener `BYPASSRLS`:** las funciones `app.*` y los triggers de auditoría son `SECURITY DEFINER` y
  leen tablas con seguridad por fila forzada. Si el dueño no se salta la seguridad por fila, devolverán vacío. Verificar al desplegar:
  `SELECT rolsuper OR rolbypassrls FROM pg_roles WHERE rolname = current_user;` ejecutado con el usuario que carga la base.

## Antes de producción
Revisión de seguridad independiente (o prueba de penetración) y pruebas automáticas de: reuso de refresh token, PKCE (verificador malo, sin verificador),
`redirect_uri` casi igual, código usado dos veces, sesión cerrada, bloqueo e intentos, replay de TOTP, y token firmado con una clave revocada. Guía de referencia: OWASP ASVS nivel 2.

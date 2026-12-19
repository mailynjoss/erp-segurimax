# erp-api

El motor del ERP SERLOGIN (Etapa 1 de la Fase 1). Es una sola aplicación con seis módulos. Las reglas del negocio
viven en la base (triggers, funciones y seguridad por fila): la API las **usa**, no las copia.

| Módulo | Ítem de la cotización | Qué hace |
|---|---|---|
| `acceso` | 1.1, 1.2, 1.7 | Login, tokens, permisos por rol; copia la cuenta a `registry` del ERP |
| `usuarios` | 1.1 | Alta de cuentas con clave temporal, roles, activar y desactivar (solo SERLOGIN) |
| `flota` | 1.3 | Los dominios de `../flota-api`, compilados desde su carpeta (sin copiarlos) |
| `inventario` | 1.4 | Productos, bodegas y maletas, proveedores, compras, movimientos y kárdex |
| `ordenes` | 1.5 | Órdenes de trabajo, historial por moto y control de aceite |
| `archivo` | 1.6 | Fotos y PDF de órdenes, compras y motos |

## Arquitectura hexagonal

Cada módulo tiene tres capas. Las flechas son "depende de": el centro no conoce a nadie.

```
  infrastructure  ──►  application  ──►  domain
  (web, jdbc,          (casos de uso     (reglas puras:
   disco, cripto)       + puertos)        valida datos)
```

- **domain**: reglas que no necesitan base ni HTTP. Ejemplos: la factura cuadra, una línea de orden válida, el
  formato de un archivo. Es Java puro.
- **application**: los casos de uso (`InventarioService`, `OrdenesService`…) y sus **puertos**. Un puerto es una
  interfaz que dice qué necesita el caso de uso, por ejemplo `InventarioRepositoryPort`.
- **infrastructure**: los **adaptadores** que cumplen esos puertos. `*JdbcAdapter` habla con PostgreSQL,
  `*Controller` expone HTTP, `AlmacenEnDisco` guarda archivos y `FirmaJwtAdapter` firma tokens.
  `*BeanConfig` conecta las piezas.

La prueba `ArquitecturaHexagonalTest` falla si `domain` o `application` importan Spring o JDBC, o si importan
`infrastructure`. Así la regla no depende de la memoria de nadie.

En los módulos nuevos el acceso a datos es por JDBC, no por JPA. Casi toda la lógica está en la base, y las
lecturas son uniones y vistas. Flota sigue con JPA, como está en `flota-api`.

## Cómo entra una petición

```
Authorization: Bearer <token>
  → AutenticacionFilter        valida el token (firma ES256, vigencia, cuenta activa)
  → PermisoInterceptor         exige el permiso de la ruta (ReglasDePermiso: una ruta sin regla responde 403)
  → Controller → Service       arma el Contexto: cooperativa, plataforma y usuario
  → JdbcAdapter                declara app.org_id y app.usuario_id; la seguridad por fila filtra el resto
```

## Login (OAuth 2.0 con PKCE)

1. `POST /oauth/login` recibe `{email, clave}`. Crea la sesión en una cookie HttpOnly y devuelve las organizaciones
   de la persona.
2. `GET /oauth/authorize?response_type=code&client_id&redirect_uri&code_challenge&code_challenge_method=S256&state&org`
   devuelve un código de un solo uso a la `redirect_uri`.
3. `POST /oauth/token` acepta dos formas:
   - `grant_type=authorization_code` (con `code_verifier`): canjea el código.
   - `grant_type=refresh_token`: renueva el token y entrega un refresh nuevo. Si alguien repite un refresh ya usado,
     se revoca toda su familia.
4. `GET /api/me` devuelve quién soy y mis permisos. `POST /api/logout` cierra la sesión. `/.well-known/jwks.json`
   publica las claves.

Con una contraseña marcada "debe cambiar", el login responde `cambio_de_clave_requerido`. Se cambia con
`POST /oauth/clave` y `{email, actual, nueva}`.

## Taller por cooperativa

Cada cooperativa tiene su inventario, sus técnicos y sus maletas. Una orden toma la cooperativa de la moto, y su
técnico y su maleta deben ser de esa cooperativa. Técnico y Vendedor son roles globales: cada cooperativa se los
asigna a su gente. SERLOGIN, como plataforma, ve todo.

## Levantar en desarrollo

```bash
# 1. Bases desde cero, en un PostgreSQL 16 (borra serlogin_erp y serlogin_central)
PGHOST=127.0.0.1 PGPORT=5432 PGUSER=postgres ./db/cargar_desarrollo.sh

# 2. API
export ERP_DB_PASSWORD=serlogin_app_local CENTRAL_DB_PASSWORD=central_api_local
export ACCESO_CLAVE_CIFRADO=$(head -c 32 /dev/urandom | base64)   # guárdela: cifra la clave de firma
export ACCESO_COOKIE_SEGURA=false                                 # solo sin HTTPS, en local
./mvnw spring-boot:run                                            # http://127.0.0.1:8080
./mvnw test                                                       # pruebas
```

Usuarios de prueba (contraseña `Desarrollo-2026`):

| Usuario | Rol | Organización |
|---|---|---|
| `admin@desarrollo.test` | Administrador | SERLOGIN |
| `monitoreo@desarrollo.test` | Oficial de monitoreo | SERLOGIN |
| `tecnico@desarrollo.test` | Técnico | SERLOGIN y Cooperativa Demo Norte |
| `vendedor@desarrollo.test` | Vendedor | SERLOGIN y Cooperativa Demo Norte |
| `consulta@desarrollo.test` | Solo lectura | Cooperativa Demo Norte |

El cliente OAuth de prueba es `serlogin-erp-desarrollo`, público, con la redirect
`https://localhost:3000/auth/callback`.

## Variables de entorno

| Variable | Para qué |
|---|---|
| `ERP_DB_URL`, `ERP_DB_USER`, `ERP_DB_PASSWORD` | Conexión a `serlogin_erp`, con el rol `serlogin_app` |
| `CENTRAL_DB_URL`, `CENTRAL_DB_USER`, `CENTRAL_DB_PASSWORD` | Conexión a `serlogin_central`, con el rol `central_api` |
| `ACCESO_CLAVE_CIFRADO` | 32 bytes en base64 que cifran la clave privada de firma. Va en un gestor de secretos, nunca en el repositorio. |
| `ACCESO_EMISOR` | URL pública de la API (`iss` de los tokens) |
| `ACCESO_URL_LOGIN` | Pantalla de login a la que `/oauth/authorize` manda a quien no tiene sesión |
| `ERP_ORG_PLATAFORMA` | Id de SERLOGIN en las dos bases (por defecto 1) |
| `ARCHIVOS_DIR`, `ARCHIVOS_MAX_BYTES` | Carpeta de las fotos y anexos, y tamaño máximo (10 MB) |

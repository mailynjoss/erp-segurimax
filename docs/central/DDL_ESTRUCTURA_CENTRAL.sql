-- =====================================================================
-- SERLOGIN — Base CENTRAL (serlogin_central): SOLO LA ESTRUCTURA
-- Generado del catálogo de la base el 2026-10-24. No lo edites a mano: se regenera con
--   node db/diagramas/ddl_estructura.js
--
-- Qué trae: tablas, columnas, claves primarias, únicos, restricciones CHECK, claves foráneas e índices, cada tabla y cada
-- columna con su nota. Qué NO trae: datos, triggers, vistas, seguridad por fila (RLS), permisos del rol de la API ni las
-- funciones del negocio. Eso está completo en db/central/ddl_central.sql y db/central/rls_central.sql.
-- Para cargarlo solo en una base vacía; lleva las funciones pequeñas que usan un DEFAULT o un CHECK.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS citext;

CREATE SCHEMA IF NOT EXISTS central;
CREATE SCHEMA IF NOT EXISTS oauth;
CREATE SCHEMA IF NOT EXISTS app;

CREATE OR REPLACE FUNCTION app.usuario_actual()
 RETURNS bigint
 LANGUAGE sql
 STABLE PARALLEL SAFE
AS $function$
    SELECT nullif(current_setting('app.usuario_id', true), '')::bigint
$function$;

CREATE OR REPLACE FUNCTION central.parametro_valido(p_clave text, p_valor text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
  WITH l AS (SELECT v.minimo, v.maximo FROM (VALUES
      ('token_acceso_minutos', 5, 15), ('refresh_dias', 1, 90), ('cache_permisos_segundos', 0, 300),
      ('login_intentos_max', 3, 10), ('login_bloqueo_minutos', 1, 1440), ('clave_largo_minimo', 8, 128), ('clave_historial', 0, 24), ('sesion_horas', 1, 720)
  ) AS v(clave, minimo, maximo) WHERE v.clave = p_clave)
  SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM l) THEN TRUE
              WHEN p_valor !~ '^[0-9]{1,9}$' THEN FALSE
              ELSE p_valor::int BETWEEN (SELECT minimo FROM l) AND (SELECT maximo FROM l) END
$function$;

CREATE OR REPLACE FUNCTION oauth.redirect_uris_validas(p_uris text[])
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
    SELECT coalesce(bool_and(u ~ '^https://[^[:space:]#*]+$'), TRUE) FROM unnest(p_uris) AS u
$function$;

-- ═══ esquema central ════════════════════════════════════════════════════════════

-- Verbos posibles dentro de un módulo (crear, leer, aprobar...).
CREATE TABLE central.accion (
    accion_id BIGSERIAL,
    modulo_id BIGINT NOT NULL,
    codigo TEXT NOT NULL,
    nombre TEXT NOT NULL,
    descripcion TEXT,
    activo BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT accion_pkey PRIMARY KEY (accion_id),
    CONSTRAINT uq_accion_codigo UNIQUE (modulo_id, codigo),
    CONSTRAINT uq_accion_modulo_pk UNIQUE (modulo_id, accion_id)
);

-- Catálogo de aplicaciones de la plataforma (ERP, GPS, app móvil, procesos por lotes...), cada una descrita con su
-- tipo, responsable, criticidad y estado. Es única; sus credenciales OAuth (una por entorno) están en
-- oauth.credencial_cliente y sus módulos cuelgan de ella. No se borra: la baja es el estado «baja», que corta de una
-- vez todos sus accesos. Solo la plataforma la ve y la escribe.
CREATE TABLE central.aplicacion (
    app_id BIGSERIAL,
    -- Identificador público de la aplicación (el que ve la API). No se cambia.
    uuid UUID NOT NULL DEFAULT gen_random_uuid(),
    codigo TEXT NOT NULL,
    nombre TEXT NOT NULL,
    descripcion TEXT,
    tipo TEXT NOT NULL,
    -- Alta, media o baja. Ordena el soporte y las revisiones: se revisan primero las de criticidad alta
    -- (cat_criticidad.orden).
    criticidad TEXT NOT NULL DEFAULT 'media'::text,
    -- En desarrollo, en producción, en retiro o dada de baja. Pasar a «baja» es definitivo: revoca las credenciales
    -- de todos sus entornos y con ellas sus refresh tokens, y la aplicación no se reactiva (se registra otra).
    estado TEXT NOT NULL DEFAULT 'desarrollo'::text,
    -- Área de SERLOGIN dueña de la aplicación; a ella se dirigen el soporte y las revisiones de acceso.
    area_responsable TEXT NOT NULL,
    -- Correo de la persona a quien llamar cuando la aplicación falla o se sospecha un acceso indebido.
    contacto_tecnico CITEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Desde qué versión se soporta la aplicación. Quien use una menor debe (o conviene que) actualice, según
    -- actualizacion_obligatoria.
    version_minima_id BIGINT,
    -- Si es verdadero, quien tenga una versión menor que la mínima no puede seguir usando la aplicación hasta
    -- actualizar. Exige haber fijado una versión mínima.
    actualizacion_obligatoria BOOLEAN NOT NULL DEFAULT false,
    CONSTRAINT aplicacion_pkey PRIMARY KEY (app_id),
    CONSTRAINT uq_aplicacion_codigo UNIQUE (codigo),
    CONSTRAINT uq_aplicacion_uuid UNIQUE (uuid),
    CONSTRAINT ck_aplicacion_area CHECK ((btrim(area_responsable) <> ''::text)),
    CONSTRAINT ck_aplicacion_codigo CHECK ((codigo ~ '^[a-z][a-z0-9-]*$'::text)),
    CONSTRAINT ck_aplicacion_contacto CHECK ((contacto_tecnico ~ '^[^@[:space:]]+@[^@[:space:]]+$'::citext)),
    CONSTRAINT ck_aplicacion_obligatoria CHECK (((NOT actualizacion_obligatoria) OR (version_minima_id IS NOT NULL)))
);
CREATE INDEX ix_aplicacion_criticidad ON central.aplicacion (criticidad);
CREATE INDEX ix_aplicacion_estado ON central.aplicacion (estado);
CREATE INDEX ix_aplicacion_tipo ON central.aplicacion (tipo);

-- Cada versión publicada de una aplicación (2.4.1 = mayor.menor.parche). El estado dice qué hacer con quien la usa:
-- vigente (sigue), obsoleta (funciona, conviene actualizar) o bloqueada (no debe usarse). No se borra: se bloquea.
-- Solo la plataforma la ve; la API pregunta con app.version_evaluar.
CREATE TABLE central.aplicacion_version (
    version_id BIGSERIAL,
    app_id BIGINT NOT NULL,
    mayor INTEGER NOT NULL,
    menor INTEGER NOT NULL,
    parche INTEGER NOT NULL,
    -- El texto 2.4.1, armado solo a partir de mayor, menor y parche.
    version TEXT GENERATED ALWAYS AS (((((mayor)::text || '.'::text) || (menor)::text) || '.'::text) || (parche)::text) STORED,
    -- Vigente, obsoleta o bloqueada (cat_estado_version).
    estado TEXT NOT NULL DEFAULT 'vigente'::text,
    -- Cuándo se publicó la versión.
    publicada_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    notas TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT aplicacion_version_pkey PRIMARY KEY (version_id),
    CONSTRAINT uq_aplicacion_version UNIQUE (app_id, mayor, menor, parche),
    CONSTRAINT uq_aplicacion_version_pk UNIQUE (app_id, version_id),
    CONSTRAINT ck_version_mayor CHECK ((mayor >= 0)),
    CONSTRAINT ck_version_menor CHECK ((menor >= 0)),
    CONSTRAINT ck_version_parche CHECK ((parche >= 0))
);
CREATE INDEX ix_aplicacion_version_estado ON central.aplicacion_version (estado);

-- Auditoría de identidad: quién creó o cambió organizaciones, usuarios, roles y permisos. La escribe
-- central.trg_auditar con el antes y el después en JSONB, sin secretos. La auditoría del negocio (compras, órdenes,
-- vehículos...) está en comun.audit_log de cada base de negocio.
CREATE TABLE central.audit_log (
    audit_id BIGSERIAL,
    org_id BIGINT,
    usuario_id BIGINT,
    -- Esquema y tabla afectada, en texto. Sin FK: debe poder auditar incluso lo que ya se borró.
    entidad TEXT NOT NULL,
    entidad_id BIGINT,
    accion TEXT NOT NULL,
    -- Fila completa antes del cambio, sin secretos. JSONB para no atarse a las columnas de cada tabla.
    datos_antes JSONB,
    datos_despues JSONB,
    ip INET,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT audit_log_pkey PRIMARY KEY (audit_id),
    CONSTRAINT ck_audit_accion CHECK ((accion = ANY (ARRAY['insert'::text, 'update'::text, 'delete'::text, 'login'::text, 'logout'::text, 'otro'::text])))
);
CREATE INDEX ix_audit_entidad ON central.audit_log (entidad, entidad_id);
CREATE INDEX ix_audit_log_usuario_id ON central.audit_log (usuario_id);
CREATE INDEX ix_audit_org_fecha ON central.audit_log (org_id, created_at DESC);

-- Criticidad de una aplicación: alta, media o baja.
CREATE TABLE central.cat_criticidad (
    codigo TEXT NOT NULL,
    nombre TEXT NOT NULL,
    -- 1 = la que se atiende y se revisa primero.
    orden SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT true,
    CONSTRAINT cat_criticidad_pkey PRIMARY KEY (codigo)
);

-- Entornos en los que corre una aplicación: desarrollo, pruebas y producción. Cada uno tiene su propia credencial
-- OAuth.
CREATE TABLE central.cat_entorno (
    codigo TEXT NOT NULL,
    nombre TEXT NOT NULL,
    orden SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT true,
    CONSTRAINT cat_entorno_pkey PRIMARY KEY (codigo)
);

-- Ciclo de vida de una aplicación: en desarrollo, en producción, en retiro, dada de baja.
CREATE TABLE central.cat_estado_aplicacion (
    codigo TEXT NOT NULL,
    nombre TEXT NOT NULL,
    orden SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT true,
    CONSTRAINT cat_estado_aplicacion_pkey PRIMARY KEY (codigo)
);

-- Estados de una versión de aplicación: vigente, obsoleta y bloqueada.
CREATE TABLE central.cat_estado_version (
    codigo TEXT NOT NULL,
    nombre TEXT NOT NULL,
    orden SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT true,
    CONSTRAINT cat_estado_version_pkey PRIMARY KEY (codigo)
);

-- Tipos de aplicación: web, móvil, escritorio, API o servicio, proceso por lotes. Catálogo paramétrico: agregar un
-- tipo es insertar una fila, no cambiar la estructura.
CREATE TABLE central.cat_tipo_aplicacion (
    codigo TEXT NOT NULL,
    nombre TEXT NOT NULL,
    orden SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT true,
    CONSTRAINT cat_tipo_aplicacion_pkey PRIMARY KEY (codigo)
);

-- Lista cerrada de tipos de evento de sesión. Agregar un tipo es insertar una fila (solo la plataforma).
CREATE TABLE central.cat_tipo_evento (
    codigo TEXT NOT NULL,
    nombre TEXT NOT NULL,
    orden SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT true,
    CONSTRAINT cat_tipo_evento_pkey PRIMARY KEY (codigo)
);

-- Tipos de enlace de un solo uso: recuperación de contraseña, verificación de correo e invitación.
CREATE TABLE central.cat_tipo_token_accion (
    codigo TEXT NOT NULL,
    nombre TEXT NOT NULL,
    orden SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT true,
    CONSTRAINT cat_tipo_token_accion_pkey PRIMARY KEY (codigo)
);

-- Cada versión del catálogo de permisos de una aplicación: un número y la fecha en que se publicó. Qué permisos tenía
-- cada versión sale de la vigencia de los permisos (v_catalogo_permiso); comparando dos versiones se ve qué cambió y
-- cuándo.
CREATE TABLE central.catalogo_version (
    catalogo_version_id BIGSERIAL,
    app_id BIGINT NOT NULL,
    numero INTEGER NOT NULL,
    publicada_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    notas TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT catalogo_version_pkey PRIMARY KEY (catalogo_version_id),
    CONSTRAINT uq_catalogo_version UNIQUE (app_id, numero),
    CONSTRAINT ck_catalogo_numero CHECK ((numero > 0))
);

-- Una contraseña por persona (solo su huella), válida en todas sus cuentas. La ve y la cambia solo la propia persona
-- o la plataforma. Va separada de la persona para poder auditar el resto sin tocar el secreto.
CREATE TABLE central.credencial (
    credencial_id BIGSERIAL,
    persona_id BIGINT NOT NULL,
    -- Nunca texto plano; se excluye de la auditoría automática. Cámbiala solo con app.clave_cambiar.
    hash_password TEXT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT true,
    -- Cuándo se cambió por última vez.
    cambiada_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Verdadero = la persona debe cambiarla al entrar (contraseña temporal o de invitación). El administrador del
    -- seed nace así.
    debe_cambiar BOOLEAN NOT NULL DEFAULT false,
    -- Intentos de contraseña fallidos seguidos. Al llegar al máximo (login_intentos_max) se bloquea. Los maneja
    -- app.login_fallido; un ingreso correcto lo borra.
    intentos_fallidos INTEGER NOT NULL DEFAULT 0,
    -- Hasta cuándo no se acepta la contraseña, por demasiados intentos. Vencido, un fallo nuevo empieza la cuenta de
    -- cero. La API no modifica esta tabla directo: usa las funciones.
    bloqueada_hasta TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT credencial_pkey PRIMARY KEY (credencial_id),
    CONSTRAINT uq_credencial_persona UNIQUE (persona_id),
    CONSTRAINT ck_credencial_hash CHECK ((hash_password ~ '^\$(2[aby]\$[0-9]{2}\$|argon2(id|i|d)\$)'::text)) NOT VALID,
    CONSTRAINT ck_credencial_intentos CHECK ((intentos_fallidos >= 0))
);

-- Las contraseñas anteriores de cada persona (solo su huella), para que no se repitan: al cambiarla la API compara la
-- nueva con las últimas (app.clave_historial). Nadie la lee directo: solo las funciones de CENTRAL.
CREATE TABLE central.credencial_historial (
    historial_id BIGSERIAL,
    persona_id BIGINT NOT NULL,
    hash_password TEXT NOT NULL,
    creada_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT credencial_historial_pkey PRIMARY KEY (historial_id)
);
CREATE INDEX ix_credencial_historial_persona ON central.credencial_historial (persona_id, creada_en DESC);

-- Tokens push por dispositivo, para mandar notificaciones. Un usuario puede tener varios (celular, tablet, web).
CREATE TABLE central.dispositivo (
    dispositivo_id BIGSERIAL,
    usuario_id BIGINT NOT NULL,
    plataforma TEXT NOT NULL,
    push_token TEXT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT true,
    ultimo_uso TIMESTAMPTZ,
    revocado_en TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT dispositivo_pkey PRIMARY KEY (dispositivo_id),
    CONSTRAINT uq_dispositivo_token UNIQUE (plataforma, push_token),
    CONSTRAINT ck_dispositivo_plataforma CHECK ((plataforma = ANY (ARRAY['ios'::text, 'android'::text, 'web'::text]))),
    CONSTRAINT ck_dispositivo_revocado CHECK (((revocado_en IS NULL) OR (NOT activo)))
);
CREATE INDEX ix_dispositivo_usuario ON central.dispositivo (usuario_id);

-- El segundo factor de una persona (TOTP: el código de 6 dígitos de una aplicación del celular). El secreto se guarda
-- cifrado por la API. Nace sin confirmar y cuenta como segundo factor solo cuando la persona demuestra un código
-- correcto. Un solo factor activo por persona. Lo ven y lo cambian solo la propia persona o la plataforma.
CREATE TABLE central.factor_mfa (
    factor_id BIGSERIAL,
    persona_id BIGINT NOT NULL,
    tipo TEXT NOT NULL DEFAULT 'totp'::text,
    nombre TEXT NOT NULL DEFAULT 'Aplicación de autenticación'::text,
    -- El secreto del TOTP, cifrado por la API con una clave que no está en la base. No se guarda en la auditoría.
    secreto_cifrado TEXT NOT NULL,
    -- Cuándo la persona demostró tener el factor. Vacío = todavía no cuenta.
    confirmado_en TIMESTAMPTZ,
    -- El último intervalo de 30 segundos aceptado: un código ya usado no sirve otra vez (UPDATE ... WHERE ultimo_paso
    -- < paso).
    ultimo_paso BIGINT,
    activo BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT factor_mfa_pkey PRIMARY KEY (factor_id),
    CONSTRAINT ck_factor_mfa_tipo CHECK ((tipo = 'totp'::text))
);
CREATE UNIQUE INDEX uq_factor_mfa_activo ON central.factor_mfa (persona_id) WHERE activo;

-- Puente para migrar desde los sistemas anteriores: qué cuenta de cada sistema legado corresponde a qué usuario de
-- CENTRAL. Las duplicadas apuntan al usuario que se conservó y las huérfanas (sin persona) no se migran. Solo la
-- plataforma lo ve.
CREATE TABLE central.mapeo_usuario_legado (
    mapeo_id BIGSERIAL,
    sistema TEXT NOT NULL,
    legado_id TEXT NOT NULL,
    persona_id BIGINT,
    -- pendiente (sin decidir), migrado, duplicado (apunta al usuario conservado) o huerfano (cuenta sin persona).
    -- Migrado y duplicado exigen usuario.
    estado TEXT NOT NULL DEFAULT 'pendiente'::text,
    documento TEXT,
    notas TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT mapeo_usuario_legado_pkey PRIMARY KEY (mapeo_id),
    CONSTRAINT uq_mapeo_legado UNIQUE (sistema, legado_id),
    CONSTRAINT ck_mapeo_estado CHECK ((estado = ANY (ARRAY['pendiente'::text, 'migrado'::text, 'duplicado'::text, 'huerfano'::text]))),
    CONSTRAINT ck_mapeo_persona CHECK (((estado = ANY (ARRAY['migrado'::text, 'duplicado'::text])) = (persona_id IS NOT NULL)))
);
CREATE INDEX ix_mapeo_usuario_legado_persona_id ON central.mapeo_usuario_legado (persona_id);

-- Códigos de respaldo de un solo uso, por si la persona pierde el celular. Solo se guarda su huella; cada uno se
-- gasta una vez.
CREATE TABLE central.mfa_codigo_recuperacion (
    codigo_id BIGSERIAL,
    persona_id BIGINT NOT NULL,
    codigo_hash TEXT NOT NULL,
    usado_en TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT mfa_codigo_recuperacion_pkey PRIMARY KEY (codigo_id),
    CONSTRAINT uq_mfa_recuperacion UNIQUE (persona_id, codigo_hash)
);

-- Catálogo de módulos de cada aplicación, en dos niveles: el módulo (inventario, flota...) y sus submódulos
-- (inventario.compras, flota.vehiculos...). Los permisos se piden sobre el nivel fino: un módulo con submódulos solo
-- los agrupa, y uno sin submódulos (reportes) tiene permisos directos. Es el mismo en todos sus entornos.
-- comercial.plan_modulo, en la base de negocio, guarda el código del módulo en texto porque no puede tener FK hacia
-- aquí.
CREATE TABLE central.modulo (
    modulo_id BIGSERIAL,
    -- La aplicación dueña de este módulo: al emitir un token para una credencial de esa aplicación solo se incluyen
    -- los permisos de sus módulos.
    app_id BIGINT NOT NULL,
    -- Vacío = módulo. Con valor = submódulo de ese módulo, que debe ser de la misma aplicación. Solo dos niveles: un
    -- submódulo no tiene submódulos.
    modulo_padre_id BIGINT,
    -- Módulo: inventario. Submódulo: inventario.compras (el código del módulo, un punto y el del submódulo). No se
    -- cambia: forma parte del código de sus permisos.
    codigo TEXT NOT NULL,
    nombre TEXT NOT NULL,
    descripcion TEXT,
    activo BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT modulo_pkey PRIMARY KEY (modulo_id),
    CONSTRAINT uq_modulo_app_pk UNIQUE (app_id, modulo_id),
    CONSTRAINT uq_modulo_codigo UNIQUE (codigo),
    CONSTRAINT ck_modulo_codigo CHECK ((codigo ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)?$'::text)),
    CONSTRAINT ck_modulo_nivel CHECK (((modulo_padre_id IS NULL) = (POSITION(('.'::text) IN (codigo)) = 0)))
);
CREATE INDEX ix_modulo_padre ON central.modulo (modulo_padre_id) WHERE (modulo_padre_id IS NOT NULL);

-- La organización dueña de los datos: SERLOGIN (la plataforma), SEGURIMAX o cada cooperativa cliente. Se replica sin
-- FK real en el esquema registry de cada base de negocio.
CREATE TABLE central.organizacion (
    org_id BIGSERIAL,
    -- Identificador público: es el que ve la API en lugar del número secuencial, para que no se puedan adivinar
    -- registros. No se cambia.
    uuid UUID NOT NULL DEFAULT gen_random_uuid(),
    slug CITEXT NOT NULL,
    nombre TEXT NOT NULL,
    ruc TEXT NOT NULL,
    -- serlogin = la plataforma, ve todo. segurimax y cliente = cada organización normal.
    tipo TEXT NOT NULL,
    estado TEXT NOT NULL DEFAULT 'activa'::text,
    pais CHARACTER(2) NOT NULL DEFAULT 'EC'::bpchar,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Dar de baja libera el slug y el RUC para poder reusarlos.
    deleted_at TIMESTAMPTZ,
    CONSTRAINT organizacion_pkey PRIMARY KEY (org_id),
    CONSTRAINT uq_organizacion_uuid UNIQUE (uuid),
    CONSTRAINT ck_organizacion_estado CHECK ((estado = ANY (ARRAY['activa'::text, 'suspendida'::text, 'baja'::text]))),
    CONSTRAINT ck_organizacion_tipo CHECK ((tipo = ANY (ARRAY['serlogin'::text, 'segurimax'::text, 'cliente'::text])))
);
CREATE UNIQUE INDEX uq_organizacion_ruc ON central.organizacion (pais, ruc) WHERE (deleted_at IS NULL);
CREATE UNIQUE INDEX uq_organizacion_slug ON central.organizacion (slug) WHERE (deleted_at IS NULL);

-- Parámetros de configuración clave/valor. org_id NULL = valor por defecto de la plataforma; con org_id, lo pisa para
-- esa organización, pero nunca fuera de los límites de seguridad: token de acceso de 5 a 15 minutos, refresh token de
-- 1 a 90 días y caché de permisos de 0 a 300 segundos.
CREATE TABLE central.parametro_config (
    param_id BIGSERIAL,
    org_id BIGINT,
    clave TEXT NOT NULL,
    valor TEXT NOT NULL,
    -- Cómo interpretar "valor" (siempre texto en la columna): string, int, decimal, bool o json.
    tipo_valor TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT parametro_config_pkey PRIMARY KEY (param_id),
    CONSTRAINT uq_parametro_clave UNIQUE NULLS NOT DISTINCT (org_id, clave),
    CONSTRAINT ck_parametro_limites CHECK (central.parametro_valido(clave, valor)),
    CONSTRAINT ck_parametro_tipo CHECK ((tipo_valor = ANY (ARRAY['string'::text, 'int'::text, 'decimal'::text, 'bool'::text, 'json'::text])))
);

-- La combinación módulo + acción que se puede otorgar a un rol. Su código es un contrato estable con las
-- aplicaciones: no se cambia. Una clave foránea compuesta (módulo, acción) obliga a que la acción pertenezca al
-- módulo.
CREATE TABLE central.permiso (
    permiso_id BIGSERIAL,
    modulo_id BIGINT NOT NULL,
    accion_id BIGINT NOT NULL,
    -- La aplicación del permiso: es la de su módulo y la pone la base, no quien lo crea.
    app_id BIGINT NOT NULL,
    -- módulo:acción, por ejemplo inventario.compras:leer. Único y fijo: cada app decide qué hace con él.
    codigo TEXT NOT NULL,
    -- Qué permite, en palabras claras. Obligatoria: es el catálogo documentado que se revisa en las auditorías de
    -- accesos.
    descripcion TEXT NOT NULL,
    vigente_desde TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Vacío = el permiso sigue existiendo. Con fecha, se retiró: deja de dar acceso y no sale en las versiones del
    -- catálogo posteriores. El permiso no se borra.
    vigente_hasta TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT permiso_pkey PRIMARY KEY (permiso_id),
    CONSTRAINT uq_permiso_app_pk UNIQUE (app_id, permiso_id),
    CONSTRAINT uq_permiso_codigo UNIQUE (codigo),
    CONSTRAINT ck_permiso_codigo CHECK ((codigo ~ '^[a-z][a-z0-9_.]*:[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT ck_permiso_descripcion CHECK ((btrim(descripcion) <> ''::text)),
    CONSTRAINT ck_permiso_vigencia CHECK (((vigente_hasta IS NULL) OR (vigente_hasta >= vigente_desde)))
);
CREATE INDEX ix_permiso_modulo_accion ON central.permiso (modulo_id, accion_id);

-- La persona real, única en todo el sistema: se identifica por documento y por correo y tiene una sola contraseña.
-- Sus cuentas en cada organización son filas de usuario. Cambiar sus datos afecta a todas sus organizaciones, por eso
-- solo lo hace la plataforma o la propia persona. No se borra: se da de baja.
CREATE TABLE central.persona (
    persona_id BIGSERIAL,
    -- Identificador público (el que ve la API). No se cambia.
    uuid UUID NOT NULL DEFAULT gen_random_uuid(),
    tipo_documento TEXT NOT NULL,
    documento TEXT NOT NULL,
    nombres TEXT NOT NULL,
    -- Único entre las personas activas. Con él inicia sesión; si tiene cuentas en varias organizaciones, la API le
    -- pregunta a cuál entra.
    email CITEXT NOT NULL,
    -- Cuándo se comprobó que el correo es de la persona (con un enlace de un solo uso). Se borra si cambia el correo.
    email_verificado_en TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at TIMESTAMPTZ,
    CONSTRAINT persona_pkey PRIMARY KEY (persona_id),
    CONSTRAINT uq_persona_uuid UNIQUE (uuid),
    CONSTRAINT ck_persona_email CHECK ((email ~ '^[^@[:space:]]+@[^@[:space:]]+$'::citext)) NOT VALID,
    CONSTRAINT ck_persona_tipo_documento CHECK ((tipo_documento = ANY (ARRAY['cedula'::text, 'ruc'::text, 'pasaporte'::text])))
);
CREATE UNIQUE INDEX uq_persona_documento ON central.persona (tipo_documento, documento) WHERE (deleted_at IS NULL);
CREATE UNIQUE INDEX uq_persona_email ON central.persona (email) WHERE (deleted_at IS NULL);

-- Conjunto de permisos con nombre, siempre de UNA aplicación (aplicación → rol → permiso): solo puede reunir permisos
-- de esa aplicación. org_id NULL = rol global de la aplicación (lo ve y asigna cualquier organización); con org_id,
-- es un rol propio de esa organización. Se desactiva con activo; no se borra.
CREATE TABLE central.rol (
    rol_id BIGSERIAL,
    -- Identificador público del rol (el que ve la API). No se cambia.
    uuid UUID NOT NULL DEFAULT gen_random_uuid(),
    org_id BIGINT,
    -- La aplicación a la que pertenece el rol. Un nombre de rol puede repetirse en otra aplicación de la misma
    -- organización.
    app_id BIGINT NOT NULL,
    nombre TEXT NOT NULL,
    descripcion TEXT,
    activo BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT rol_pkey PRIMARY KEY (rol_id),
    CONSTRAINT uq_rol_app_pk UNIQUE (app_id, rol_id),
    CONSTRAINT uq_rol_nombre UNIQUE NULLS NOT DISTINCT (org_id, app_id, nombre),
    CONSTRAINT uq_rol_uuid UNIQUE (uuid)
);

-- Qué permisos trae cada rol. No se borra: quitar un permiso es ponerle fecha a vigente_hasta, y así queda el
-- historial (v_permiso_historial).
CREATE TABLE central.rol_permiso (
    rol_permiso_id BIGSERIAL,
    rol_id BIGINT NOT NULL,
    permiso_id BIGINT NOT NULL,
    -- La aplicación del rol y del permiso: tiene que ser la misma, y la base lo exige (claves foráneas compuestas).
    -- La API no puede cambiarla.
    app_id BIGINT NOT NULL,
    vigente_desde TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Vacío = sigue vigente. Con fecha, el permiso dejó de ser del rol desde ese momento.
    vigente_hasta TIMESTAMPTZ,
    -- Quién hizo la asignación: el usuario de la petición. Vacío en seeds y migraciones.
    otorgado_por BIGINT DEFAULT app.usuario_actual(),
    CONSTRAINT rol_permiso_pkey PRIMARY KEY (rol_permiso_id),
    CONSTRAINT ck_rol_permiso_vigencia CHECK (((vigente_hasta IS NULL) OR (vigente_hasta >= vigente_desde)))
);
CREATE INDEX ix_rol_permiso_otorgado_por ON central.rol_permiso (otorgado_por);
CREATE UNIQUE INDEX uq_rol_permiso_vigente ON central.rol_permiso (rol_id, permiso_id) WHERE (vigente_hasta IS NULL);

-- Enlaces de un solo uso que se mandan por correo: recuperar la contraseña, verificar el correo o invitar a una
-- persona. Solo se guarda la huella del valor; vive pocas horas y uno nuevo del mismo tipo anula el anterior. Se
-- crean y se usan con app.token_accion_crear y app.token_accion_canjear.
CREATE TABLE central.token_accion (
    token_id BIGSERIAL,
    persona_id BIGINT NOT NULL,
    tipo TEXT NOT NULL,
    valor_hash TEXT NOT NULL,
    -- El correo al que se mandó. Si la persona lo cambia después, el enlace viejo ya no verifica el correo nuevo.
    email_destino CITEXT NOT NULL,
    expira_en TIMESTAMPTZ NOT NULL,
    -- Cuándo se usó o se anuló. Con fecha, ya no sirve.
    usado_en TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT token_accion_pkey PRIMARY KEY (token_id),
    CONSTRAINT uq_token_accion_valor UNIQUE (valor_hash),
    CONSTRAINT ck_token_accion_vida CHECK ((expira_en <= (created_at + '24:00:00'::interval)))
);
CREATE INDEX ix_token_accion_persona_id ON central.token_accion (persona_id);
CREATE INDEX ix_token_accion_tipo ON central.token_accion (tipo);

-- Una cuenta = una persona en una organización. Una persona puede tener cuentas en varias organizaciones, con roles
-- distintos en cada una. Se replica mínimamente en registry.usuario de cada base de negocio con este mismo
-- usuario_id.
CREATE TABLE central.usuario (
    usuario_id BIGSERIAL,
    -- Identificador público de la cuenta (el que ve la API, por ejemplo como sujeto del token). No se cambia.
    uuid UUID NOT NULL DEFAULT gen_random_uuid(),
    persona_id BIGINT NOT NULL,
    org_id BIGINT NOT NULL,
    -- Gancho hacia RRHH; no hay FK porque ese sistema no vive aquí.
    empleado_id BIGINT,
    estado TEXT NOT NULL DEFAULT 'activo'::text,
    -- Las aplicaciones rechazan los tokens emitidos antes de esta fecha. Avanza sola cuando la cuenta deja de estar
    -- activa (baja de un empleado) y de paso se revocan sus refresh tokens.
    tokens_validos_desde TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at TIMESTAMPTZ,
    CONSTRAINT usuario_pkey PRIMARY KEY (usuario_id),
    CONSTRAINT uq_usuario_uuid UNIQUE (uuid),
    CONSTRAINT ck_usuario_estado CHECK ((estado = ANY (ARRAY['activo'::text, 'inactivo'::text, 'bloqueado'::text])))
);
CREATE INDEX ix_usuario_org ON central.usuario (org_id);
CREATE UNIQUE INDEX uq_usuario_persona_org ON central.usuario (persona_id, org_id) WHERE (deleted_at IS NULL);

-- Bitácora de sesión: inicios y cierres de sesión, intentos fallidos, bloqueos y cambios de contraseña. Lo escribe el
-- servicio de autenticación de CENTRAL; es el registro que se audita y que alimenta la revisión de accesos. Se
-- escribe solo con app.evento_registrar (la API no inserta directo), que impide registrar eventos de usuarios de otra
-- organización. usuario_id es opcional: un intento fallido de alguien no identificado también se anota.
CREATE TABLE central.usuario_evento (
    evento_id BIGSERIAL,
    usuario_id BIGINT,
    -- Qué ocurrió, de la lista cerrada cat_tipo_evento (login, login_fallido, logout, renovacion, cambio_clave,
    -- bloqueo, desbloqueo, mfa_fallido, otro).
    tipo TEXT NOT NULL,
    -- En qué aplicación ocurrió el evento.
    app_id BIGINT,
    -- La sesión de inicio de sesión (oauth.sesion), para relacionar los eventos de una misma sesión. Vacío en un
    -- intento fallido.
    sesion_id UUID,
    descripcion TEXT,
    ip INET,
    user_agent TEXT,
    creado_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT usuario_evento_pkey PRIMARY KEY (evento_id)
);
CREATE INDEX ix_usuario_evento_app_id ON central.usuario_evento (app_id);
CREATE INDEX ix_usuario_evento_sesion_id ON central.usuario_evento (sesion_id);
CREATE INDEX ix_usuario_evento_tipo ON central.usuario_evento (tipo);
CREATE INDEX ix_usuario_evento_usuario ON central.usuario_evento (usuario_id, creado_en DESC);

-- Qué roles tiene cada usuario; un usuario puede tener varios. Es la asignación que da el acceso. No se borra: quitar
-- un rol es ponerle fecha a vigente_hasta, y así se puede saber qué acceso había en cualquier fecha
-- (v_permiso_historial).
CREATE TABLE central.usuario_rol (
    usuario_rol_id BIGSERIAL,
    usuario_id BIGINT NOT NULL,
    rol_id BIGINT NOT NULL,
    -- Desde cuándo vale. Puede ser futura: la asignación todavía no da permisos hasta esa fecha.
    vigente_desde TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- Vacío = sigue vigente. Con fecha, el usuario dejó de tener el rol desde ese momento. Es la única columna que la
    -- API puede modificar (no puede mover la asignación a otro usuario o rol ni cambiar quién la otorgó), y nadie se
    -- la pone a sus propios roles.
    vigente_hasta TIMESTAMPTZ,
    -- Quién hizo la asignación: el usuario de la petición. Vacío en seeds y migraciones.
    otorgado_por BIGINT DEFAULT app.usuario_actual(),
    CONSTRAINT usuario_rol_pkey PRIMARY KEY (usuario_rol_id),
    CONSTRAINT ck_usuario_rol_vigencia CHECK (((vigente_hasta IS NULL) OR (vigente_hasta >= vigente_desde)))
);
CREATE INDEX ix_usuario_rol_otorgado_por ON central.usuario_rol (otorgado_por);
CREATE INDEX ix_usuario_rol_rol_id ON central.usuario_rol (rol_id);
CREATE UNIQUE INDEX uq_usuario_rol_vigente ON central.usuario_rol (usuario_id, rol_id) WHERE (vigente_hasta IS NULL);

-- ═══ esquema oauth ════════════════════════════════════════════════════════════

-- Las claves con que CENTRAL firma los tokens (JWT). Una sola está activa y firma; las retiradas siguen publicándose
-- (JWKS) hasta que venzan los tokens que firmaron; las revocadas ya no se publican. La clave privada se guarda
-- cifrada por la API. Nadie la toca directo: solo app.clave_firma_activa, app.clave_firma_publicas y
-- app.clave_firma_rotar.
CREATE TABLE oauth.clave_firma (
    clave_id BIGSERIAL,
    -- El identificador que va en el encabezado del token y en el JWKS, para saber con qué clave verificar.
    kid TEXT NOT NULL,
    algoritmo TEXT NOT NULL DEFAULT 'ES256'::text,
    clave_publica TEXT NOT NULL,
    -- Cifrada por la API con una clave que no está en la base. No se guarda en la auditoría.
    clave_privada_cifrada TEXT NOT NULL,
    estado TEXT NOT NULL DEFAULT 'activa'::text,
    creada_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    retirada_en TIMESTAMPTZ,
    CONSTRAINT clave_firma_pkey PRIMARY KEY (clave_id),
    CONSTRAINT uq_clave_firma_kid UNIQUE (kid),
    CONSTRAINT ck_clave_firma_algoritmo CHECK ((algoritmo = ANY (ARRAY['ES256'::text, 'RS256'::text]))),
    CONSTRAINT ck_clave_firma_estado CHECK ((estado = ANY (ARRAY['activa'::text, 'retirada'::text, 'revocada'::text]))),
    CONSTRAINT ck_clave_firma_retirada CHECK (((estado = 'activa'::text) = (retirada_en IS NULL)))
);
CREATE UNIQUE INDEX uq_clave_firma_activa ON oauth.clave_firma ((true)) WHERE (estado = 'activa'::text);

-- Código de autorización OAuth: vive 10 minutos como máximo, se canjea una sola vez, solo con la redirect_uri
-- idéntica a la del pedido y solo con el verificador PKCE que corresponde al challenge con que se pidió. Nace de una
-- sesión de inicio de sesión. Solo se guarda su huella.
CREATE TABLE oauth.codigo_autorizacion (
    codigo_id BIGSERIAL,
    cliente_id BIGINT NOT NULL,
    usuario_id BIGINT NOT NULL,
    codigo_hash TEXT NOT NULL,
    -- Debe ser HTTPS y estar entre las registradas de la aplicación; el canje la compara exacta, sin normalizar.
    redirect_uri TEXT NOT NULL,
    scopes TEXT[] NOT NULL DEFAULT '{}'::text[],
    -- PKCE: el SHA-256 del verificador (base64 para URL). Al canjear, la aplicación manda el verificador y CENTRAL
    -- comprueba que coincida: así un código robado no sirve sin él.
    code_challenge TEXT NOT NULL,
    code_challenge_method TEXT NOT NULL DEFAULT 'S256'::text,
    -- La sesión de inicio de sesión de la que nació el código; los refresh tokens que salgan de él quedan ligados a
    -- ella.
    sesion_id UUID NOT NULL,
    expira_en TIMESTAMPTZ NOT NULL,
    -- Cuándo se canjeó. Con fecha, ya no se puede usar.
    usado_en TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT codigo_autorizacion_pkey PRIMARY KEY (codigo_id),
    CONSTRAINT uq_codigo_hash UNIQUE (cliente_id, codigo_hash),
    CONSTRAINT ck_codigo_challenge CHECK ((code_challenge ~ '^[A-Za-z0-9_-]{43}$'::text)),
    CONSTRAINT ck_codigo_metodo CHECK ((code_challenge_method = 'S256'::text)),
    CONSTRAINT ck_codigo_redirect_https CHECK ((redirect_uri ~ '^https://[^[:space:]#*]+$'::text)),
    CONSTRAINT ck_codigo_vida CHECK ((expira_en <= (created_at + '00:10:00'::interval)))
);
CREATE INDEX ix_codigo_autorizacion_sesion_id ON oauth.codigo_autorizacion (sesion_id);
CREATE INDEX ix_codigo_autorizacion_usuario_id ON oauth.codigo_autorizacion (usuario_id);
CREATE INDEX ix_codigo_expira ON oauth.codigo_autorizacion (expira_en) WHERE (usado_en IS NULL);

-- La credencial OAuth de una aplicación en un entorno (desarrollo, pruebas o producción), con su client_id. Cada
-- entorno tiene la suya, con otro client_id, otro secreto y otras redirect_uri, así que lo que se filtra de uno no
-- abre los demás. Solo recibe los permisos de los módulos de su aplicación. client_secret_hash guarda el hash, nunca
-- el secreto. Alta y baja quedan en la auditoría.
CREATE TABLE oauth.credencial_cliente (
    cliente_id BIGSERIAL,
    app_id BIGINT NOT NULL,
    -- En qué entorno vale esta credencial. Una aplicación tiene como máximo una por entorno.
    entorno TEXT NOT NULL,
    -- Qué versión de la aplicación está desplegada en este entorno. Debe ser de la misma aplicación.
    version_desplegada_id BIGINT,
    client_id TEXT NOT NULL,
    -- Verdadero = es un servidor y guarda un secreto. Falso = cliente público (app móvil, de escritorio): no tiene
    -- secreto y se protege con PKCE. Una cuenta de servicio es siempre confidencial.
    confidencial BOOLEAN NOT NULL DEFAULT true,
    client_secret_hash TEXT,
    nombre TEXT NOT NULL,
    -- aplicacion (usa personas: código de autorización y refresh) o servicio (sistema a sistema: solo
    -- client_credentials). No se mezclan.
    tipo TEXT NOT NULL DEFAULT 'aplicacion'::text,
    grant_types TEXT[] NOT NULL DEFAULT '{authorization_code,refresh_token}'::text[],
    scopes TEXT[] NOT NULL DEFAULT '{}'::text[],
    -- Las únicas direcciones a las que CENTRAL devuelve al usuario. Solo HTTPS, sin comodines ni fragmentos; se
    -- comparan exactas. No pueden repetirse entre los entornos de la misma aplicación.
    redirect_uris TEXT[] NOT NULL DEFAULT '{}'::text[],
    estado TEXT NOT NULL DEFAULT 'activo'::text,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT credencial_cliente_pkey PRIMARY KEY (cliente_id),
    CONSTRAINT uq_credencial_cliente_client_id UNIQUE (client_id),
    CONSTRAINT uq_credencial_cliente_entorno UNIQUE (app_id, entorno),
    CONSTRAINT ck_cliente_confidencial CHECK ((confidencial = (client_secret_hash IS NOT NULL))),
    CONSTRAINT ck_cliente_publico CHECK ((confidencial OR (tipo = 'aplicacion'::text))),
    CONSTRAINT ck_cliente_redirect_https CHECK (oauth.redirect_uris_validas(redirect_uris)),
    CONSTRAINT ck_cliente_servicio CHECK (
CASE tipo
    WHEN 'servicio'::text THEN ((grant_types = '{client_credentials}'::text[]) AND (redirect_uris = '{}'::text[]))
    ELSE (NOT ('client_credentials'::text = ANY (grant_types)))
END),
    CONSTRAINT ck_cliente_tipo CHECK ((tipo = ANY (ARRAY['aplicacion'::text, 'servicio'::text]))),
    CONSTRAINT ck_credencial_cliente_estado CHECK ((estado = ANY (ARRAY['activo'::text, 'revocado'::text])))
);
CREATE INDEX ix_credencial_cliente_entorno ON oauth.credencial_cliente (entorno);

-- Una fila = un refresh token. Es rotativo: cada vez que se usa queda «usado» y entrega uno nuevo de la misma
-- familia; si alguien presenta uno ya usado, se revoca la familia entera (posible robo). Solo se guarda la huella
-- (valor_hash).
CREATE TABLE oauth.refresh_token (
    token_id BIGSERIAL,
    cliente_id BIGINT NOT NULL,
    usuario_id BIGINT NOT NULL,
    -- La sesión de inicio de sesión de la que nació. Si esa sesión se cierra o vence, el refresh deja de rotar. Vacío
    -- en un cliente de servicio.
    sesion_id UUID,
    valor_hash TEXT NOT NULL,
    scopes TEXT[] NOT NULL DEFAULT '{}'::text[],
    expira_en TIMESTAMPTZ NOT NULL,
    revocado BOOLEAN NOT NULL DEFAULT false,
    revocado_en TIMESTAMPTZ,
    -- Agrupa los refresh tokens que descienden de un mismo inicio de sesión: revocar la familia corta toda la cadena.
    familia_id UUID NOT NULL DEFAULT gen_random_uuid(),
    -- Cuándo se canjeó por uno nuevo. Un token con esta fecha ya no sirve: presentarlo otra vez dispara la revocación
    -- de la familia.
    usado_en TIMESTAMPTZ,
    -- El refresh token que lo sucedió.
    reemplazado_por BIGINT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT refresh_token_pkey PRIMARY KEY (token_id),
    CONSTRAINT uq_refresh_token_valor UNIQUE (cliente_id, valor_hash),
    CONSTRAINT ck_refresh_reemplazo CHECK (((reemplazado_por IS NULL) OR (usado_en IS NOT NULL))),
    CONSTRAINT ck_refresh_revocado CHECK ((revocado = (revocado_en IS NOT NULL)))
);
CREATE INDEX ix_refresh_expira ON oauth.refresh_token (expira_en) WHERE (revocado = false);
CREATE INDEX ix_refresh_familia ON oauth.refresh_token (familia_id);
CREATE INDEX ix_refresh_token_reemplazado_por ON oauth.refresh_token (reemplazado_por);
CREATE INDEX ix_refresh_token_sesion_id ON oauth.refresh_token (sesion_id);
CREATE INDEX ix_refresh_token_usuario_id ON oauth.refresh_token (usuario_id);

-- La sesión de inicio de sesión (SSO): la persona entra una vez y todas las aplicaciones la comparten. Los códigos de
-- autorización y los refresh tokens nacen de una sesión; cerrarla los invalida a todos. Dura sesion_horas (12 por
-- defecto, máximo 30 días). Se busca por su identificador (el de la cookie) con app.sesion_buscar.
CREATE TABLE oauth.sesion (
    sesion_id UUID NOT NULL DEFAULT gen_random_uuid(),
    persona_id BIGINT NOT NULL,
    ip INET,
    user_agent TEXT,
    creada_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    ultimo_uso_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    expira_en TIMESTAMPTZ NOT NULL,
    -- Cuándo pasó el segundo factor en esta sesión. Vacío = solo contraseña.
    mfa_verificado_en TIMESTAMPTZ,
    -- Cuándo se cerró (cierre de sesión, cambio de contraseña...). Con fecha, ya no vale.
    revocada_en TIMESTAMPTZ,
    CONSTRAINT sesion_pkey PRIMARY KEY (sesion_id),
    CONSTRAINT ck_sesion_vida CHECK ((expira_en <= (creada_en + '30 days'::interval)))
);
CREATE INDEX ix_sesion_persona_id ON oauth.sesion (persona_id);

-- Lista negra de access_tokens (JWT) invalidados antes de su expiración natural (logout forzado, bloqueo de cuenta),
-- identificados por el claim "jti". El access_token normal no se consulta contra la base.
CREATE TABLE oauth.token_revocado (
    jti TEXT NOT NULL,
    usuario_id BIGINT NOT NULL,
    motivo TEXT,
    expira_en TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT token_revocado_pkey PRIMARY KEY (jti)
);
CREATE INDEX ix_token_revocado_expira ON oauth.token_revocado (expira_en);
CREATE INDEX ix_token_revocado_usuario_id ON oauth.token_revocado (usuario_id);

-- ═══ claves foráneas (después de crear todas las tablas) ══════════════════════════════
ALTER TABLE central.accion
    ADD CONSTRAINT accion_modulo_id_fkey FOREIGN KEY (modulo_id) REFERENCES central.modulo(modulo_id);

ALTER TABLE central.aplicacion
    ADD CONSTRAINT aplicacion_criticidad_fkey FOREIGN KEY (criticidad) REFERENCES central.cat_criticidad(codigo);

ALTER TABLE central.aplicacion
    ADD CONSTRAINT aplicacion_estado_fkey FOREIGN KEY (estado) REFERENCES central.cat_estado_aplicacion(codigo);

ALTER TABLE central.aplicacion
    ADD CONSTRAINT aplicacion_tipo_fkey FOREIGN KEY (tipo) REFERENCES central.cat_tipo_aplicacion(codigo);

ALTER TABLE central.aplicacion
    ADD CONSTRAINT fk_aplicacion_version_minima FOREIGN KEY (app_id, version_minima_id) REFERENCES central.aplicacion_version(app_id, version_id);

ALTER TABLE central.aplicacion_version
    ADD CONSTRAINT aplicacion_version_app_id_fkey FOREIGN KEY (app_id) REFERENCES central.aplicacion(app_id);

ALTER TABLE central.aplicacion_version
    ADD CONSTRAINT aplicacion_version_estado_fkey FOREIGN KEY (estado) REFERENCES central.cat_estado_version(codigo);

ALTER TABLE central.audit_log
    ADD CONSTRAINT audit_log_org_id_fkey FOREIGN KEY (org_id) REFERENCES central.organizacion(org_id);

ALTER TABLE central.audit_log
    ADD CONSTRAINT audit_log_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES central.usuario(usuario_id);

ALTER TABLE central.catalogo_version
    ADD CONSTRAINT catalogo_version_app_id_fkey FOREIGN KEY (app_id) REFERENCES central.aplicacion(app_id);

ALTER TABLE central.credencial
    ADD CONSTRAINT credencial_persona_id_fkey FOREIGN KEY (persona_id) REFERENCES central.persona(persona_id);

ALTER TABLE central.credencial_historial
    ADD CONSTRAINT credencial_historial_persona_id_fkey FOREIGN KEY (persona_id) REFERENCES central.persona(persona_id);

ALTER TABLE central.dispositivo
    ADD CONSTRAINT dispositivo_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES central.usuario(usuario_id) ON DELETE CASCADE;

ALTER TABLE central.factor_mfa
    ADD CONSTRAINT factor_mfa_persona_id_fkey FOREIGN KEY (persona_id) REFERENCES central.persona(persona_id);

ALTER TABLE central.mapeo_usuario_legado
    ADD CONSTRAINT mapeo_usuario_legado_persona_id_fkey FOREIGN KEY (persona_id) REFERENCES central.persona(persona_id);

ALTER TABLE central.mfa_codigo_recuperacion
    ADD CONSTRAINT mfa_codigo_recuperacion_persona_id_fkey FOREIGN KEY (persona_id) REFERENCES central.persona(persona_id);

ALTER TABLE central.modulo
    ADD CONSTRAINT fk_modulo_aplicacion FOREIGN KEY (app_id) REFERENCES central.aplicacion(app_id);

ALTER TABLE central.modulo
    ADD CONSTRAINT fk_modulo_padre FOREIGN KEY (app_id, modulo_padre_id) REFERENCES central.modulo(app_id, modulo_id);

ALTER TABLE central.parametro_config
    ADD CONSTRAINT parametro_config_org_id_fkey FOREIGN KEY (org_id) REFERENCES central.organizacion(org_id);

ALTER TABLE central.permiso
    ADD CONSTRAINT fk_permiso_accion FOREIGN KEY (modulo_id, accion_id) REFERENCES central.accion(modulo_id, accion_id);

ALTER TABLE central.permiso
    ADD CONSTRAINT fk_permiso_modulo FOREIGN KEY (app_id, modulo_id) REFERENCES central.modulo(app_id, modulo_id);

ALTER TABLE central.rol
    ADD CONSTRAINT rol_app_id_fkey FOREIGN KEY (app_id) REFERENCES central.aplicacion(app_id);

ALTER TABLE central.rol
    ADD CONSTRAINT rol_org_id_fkey FOREIGN KEY (org_id) REFERENCES central.organizacion(org_id);

ALTER TABLE central.rol_permiso
    ADD CONSTRAINT fk_rol_permiso_permiso FOREIGN KEY (app_id, permiso_id) REFERENCES central.permiso(app_id, permiso_id);

ALTER TABLE central.rol_permiso
    ADD CONSTRAINT fk_rol_permiso_rol FOREIGN KEY (app_id, rol_id) REFERENCES central.rol(app_id, rol_id);

ALTER TABLE central.rol_permiso
    ADD CONSTRAINT rol_permiso_otorgado_por_fkey FOREIGN KEY (otorgado_por) REFERENCES central.usuario(usuario_id);

ALTER TABLE central.token_accion
    ADD CONSTRAINT token_accion_persona_id_fkey FOREIGN KEY (persona_id) REFERENCES central.persona(persona_id);

ALTER TABLE central.token_accion
    ADD CONSTRAINT token_accion_tipo_fkey FOREIGN KEY (tipo) REFERENCES central.cat_tipo_token_accion(codigo);

ALTER TABLE central.usuario
    ADD CONSTRAINT usuario_org_id_fkey FOREIGN KEY (org_id) REFERENCES central.organizacion(org_id);

ALTER TABLE central.usuario
    ADD CONSTRAINT usuario_persona_id_fkey FOREIGN KEY (persona_id) REFERENCES central.persona(persona_id);

ALTER TABLE central.usuario_evento
    ADD CONSTRAINT usuario_evento_app_id_fkey FOREIGN KEY (app_id) REFERENCES central.aplicacion(app_id);

ALTER TABLE central.usuario_evento
    ADD CONSTRAINT usuario_evento_sesion_id_fkey FOREIGN KEY (sesion_id) REFERENCES oauth.sesion(sesion_id);

ALTER TABLE central.usuario_evento
    ADD CONSTRAINT usuario_evento_tipo_fkey FOREIGN KEY (tipo) REFERENCES central.cat_tipo_evento(codigo);

ALTER TABLE central.usuario_evento
    ADD CONSTRAINT usuario_evento_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES central.usuario(usuario_id);

ALTER TABLE central.usuario_rol
    ADD CONSTRAINT usuario_rol_otorgado_por_fkey FOREIGN KEY (otorgado_por) REFERENCES central.usuario(usuario_id);

ALTER TABLE central.usuario_rol
    ADD CONSTRAINT usuario_rol_rol_id_fkey FOREIGN KEY (rol_id) REFERENCES central.rol(rol_id);

ALTER TABLE central.usuario_rol
    ADD CONSTRAINT usuario_rol_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES central.usuario(usuario_id);

ALTER TABLE oauth.codigo_autorizacion
    ADD CONSTRAINT codigo_autorizacion_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES oauth.credencial_cliente(cliente_id);

ALTER TABLE oauth.codigo_autorizacion
    ADD CONSTRAINT codigo_autorizacion_sesion_id_fkey FOREIGN KEY (sesion_id) REFERENCES oauth.sesion(sesion_id);

ALTER TABLE oauth.codigo_autorizacion
    ADD CONSTRAINT codigo_autorizacion_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES central.usuario(usuario_id);

ALTER TABLE oauth.credencial_cliente
    ADD CONSTRAINT credencial_cliente_app_id_fkey FOREIGN KEY (app_id) REFERENCES central.aplicacion(app_id);

ALTER TABLE oauth.credencial_cliente
    ADD CONSTRAINT credencial_cliente_entorno_fkey FOREIGN KEY (entorno) REFERENCES central.cat_entorno(codigo);

ALTER TABLE oauth.credencial_cliente
    ADD CONSTRAINT fk_cliente_version FOREIGN KEY (app_id, version_desplegada_id) REFERENCES central.aplicacion_version(app_id, version_id);

ALTER TABLE oauth.refresh_token
    ADD CONSTRAINT refresh_token_cliente_id_fkey FOREIGN KEY (cliente_id) REFERENCES oauth.credencial_cliente(cliente_id);

ALTER TABLE oauth.refresh_token
    ADD CONSTRAINT refresh_token_reemplazado_por_fkey FOREIGN KEY (reemplazado_por) REFERENCES oauth.refresh_token(token_id);

ALTER TABLE oauth.refresh_token
    ADD CONSTRAINT refresh_token_sesion_id_fkey FOREIGN KEY (sesion_id) REFERENCES oauth.sesion(sesion_id);

ALTER TABLE oauth.refresh_token
    ADD CONSTRAINT refresh_token_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES central.usuario(usuario_id);

ALTER TABLE oauth.sesion
    ADD CONSTRAINT sesion_persona_id_fkey FOREIGN KEY (persona_id) REFERENCES central.persona(persona_id);

ALTER TABLE oauth.token_revocado
    ADD CONSTRAINT token_revocado_usuario_id_fkey FOREIGN KEY (usuario_id) REFERENCES central.usuario(usuario_id);

-- =====================================================================
-- SERLOGIN — Base de datos CENTRAL (identidad y permisos)
-- Base: serlogin_central · Motor: PostgreSQL 15+
-- Versión: 3.1
-- Cambios 3.0 -> 3.1 (revisión del 2026-10-22):
--   * permiso: la acción debe pertenecer al módulo del permiso (clave foránea
--     compuesta fk_permiso_accion); antes podían contradecirse.
--   * v_permiso_usuario: qué puede hacer cada usuario (usuario -> roles -> permisos).
--   * central/seeds/001_central.seed.sql reescrito contra este DDL.
--   Principios de CENTRAL (2026-10-22), reflejados aquí:
--   * Las aplicaciones NO leen esta base: hablan con la API de CENTRAL o con tokens. Solo el
--     rol central_api (la API de CENTRAL) entra aquí (ver rls_central.sql).
--   * Los permisos son un contrato estable «recurso:acción» (ej. compras:leer), que no cambia
--     aunque cambie la base, y cada aplicación solo tiene los de su propio catálogo
--     (modulo.cliente_id). Cada app decide qué hace con el permiso.
--   * Tokens de vida corta + refresh tokens + lista de revocación; dar de baja a un usuario
--     cierra sus sesiones en la misma operación (usuarios.tokens_validos_desde).
--   * Toda asignación y revocación queda en audit_log.
--   * Tokens de acceso cortos (5 a 15 min, validado en parametro_config) y refresh tokens ROTATIVOS:
--     cada uso entrega uno nuevo y reusar uno ya usado revoca toda su familia (oauth.rotar_refresh).
--   * Baja lógica: usuarios y organizaciones no se borran, se les cambia el estado.
--   * Personas y cuentas: una PERSONA es única en todo el sistema (por documento y por correo) y tiene una
--     sola contraseña; sus cuentas en cada organización son las filas de usuario (usuario = persona + organización).
--     El ERP sigue replicando usuario_id sin cambios.
--   * Gobierno de accesos: nadie cambia sus propios roles ni los permisos de un rol que tiene; todo permiso
--     lleva su descripción (catálogo documentado); v_revision_accesos para las revisiones periódicas;
--     las cuentas de servicio (client_credentials) están separadas de las aplicaciones de personas;
--     mapeo_usuario_legado para migrar desde los sistemas anteriores.
--   * Catálogo de aplicaciones (central.aplicacion): tipo, responsable y contacto técnico, criticidad y estado, con catálogos
--     paramétricos propios (cat_*). Cada aplicación tiene una credencial OAuth por entorno (desarrollo, pruebas,
--     producción) y sus módulos cuelgan de la aplicación (modulo.app_id), no de una credencial.
--   * Módulos con submódulos (modulo.modulo_padre_id): dos niveles; los permisos se piden sobre el nivel fino y un
--     módulo con submódulos solo agrupa. El código de un módulo no se cambia (es parte del de sus permisos).
--   * Asignaciones con vigencia: usuario_rol y rol_permiso llevan vigente_desde, vigente_hasta y otorgado_por, no se borran
--     (se cierran) y v_permiso_historial responde qué acceso había en cualquier fecha.
--   * Versiones: de la aplicación (aplicacion_version: vigente, obsoleta o bloqueada; versión mínima y actualización obligatoria
--     en la aplicación; versión desplegada en cada entorno) y del catálogo de permisos (catalogo_version, con la vigencia de
--     los permisos). app.version_evaluar dice qué hacer con una versión concreta. La versión de la API va en la ruta (/v1).
--   * Aplicación -> rol -> permiso: cada rol es de una aplicación (rol.app_id) y solo reúne permisos de esa aplicación
--     (claves foráneas compuestas en rol_permiso). El permiso toma su aplicación de su módulo.
--   * Bitácora de sesión cerrada: usuario_evento.tipo sale de un catálogo (cat_tipo_evento), guarda la aplicación y la sesión, y se
--     escribe solo con app.evento_registrar (una organización no puede registrar eventos de usuarios de otra).
--   * Contraseñas robustas: la credencial lleva cuándo se cambió, si hay que cambiarla al entrar y los intentos fallidos con su bloqueo;
--     hay historial de contraseñas (para no repetirlas) y enlaces de un solo uso por correo (recuperar, verificar, invitar).
--   * Segundo factor (TOTP): factor_mfa (secreto cifrado por la API, un solo factor activo por persona) y códigos de respaldo de un solo
--     uso; la revisión de accesos muestra quién lo tiene. Solo la propia persona o la plataforma los toca.
--   * Autenticación propia completa: PKCE obligatorio en el código de autorización, clientes públicos sin secreto, sesiones de inicio de sesión
--     (SSO) de las que nacen códigos y refresh tokens, y claves de firma de los tokens con rotación (JWKS).
--   * Identificador público: organizacion, persona, usuario, aplicacion y rol llevan un uuid, que es el que ve la API
--     (el número secuencial queda interno, para no dejar adivinar registros). El uuid no se cambia.
--   * OAuth: las redirect_uri de cada aplicación se registran y deben ser HTTPS; el código de
--     autorización dura poco, se usa una vez y solo vale con la redirect_uri exacta (oauth.codigo_canjear).
--     El `state` lo valida la aplicación cliente.
-- =====================================================================
-- Esta base es COMPARTIDA por varios sistemas (ERP, GPS, panel de auditoría…).
-- Guarda quién eres y qué puedes: organizaciones, usuarios, credenciales,
-- roles y permisos, aplicaciones OAuth. NADA del negocio vive aquí.
--
-- Cada sistema tiene su propia base de negocio con un esquema `registry` que
-- replica lo mínimo de organizacion y usuario (id, nombre, tipo, estado) para
-- poder poner claves foráneas locales: entre bases no hay FK. La réplica la
-- mantiene el backend en la misma operación que cambia el dato aquí.
--
-- Se carga junto con rls_central.sql, que va después.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE EXTENSION IF NOT EXISTS citext;

DO $$ BEGIN
    EXECUTE format('ALTER DATABASE %I SET timezone TO %L', current_database(), 'America/Guayaquil');
END $$;
SET timezone TO 'America/Guayaquil';

CREATE SCHEMA IF NOT EXISTS central;
CREATE SCHEMA IF NOT EXISTS oauth;
CREATE SCHEMA IF NOT EXISTS app;

-- Contexto de la petición: SELECT set_config('app.org_id','5',true), set_config('app.usuario_id','42',true);
CREATE OR REPLACE FUNCTION app.org_actual() RETURNS bigint
LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT nullif(current_setting('app.org_id', true), '')::bigint
$$;
CREATE OR REPLACE FUNCTION app.usuario_actual() RETURNS bigint
LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT nullif(current_setting('app.usuario_id', true), '')::bigint
$$;
CREATE OR REPLACE FUNCTION app.es_plataforma() RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1 FROM central.organizacion
        WHERE org_id = app.org_actual() AND tipo = 'serlogin' AND estado = 'activa' AND deleted_at IS NULL);
END;
$$;

CREATE OR REPLACE FUNCTION public.trg_set_updated_at()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;


-- =====================================================================
-- IDENTIDAD
-- =====================================================================

CREATE TABLE central.organizacion (
    org_id       BIGSERIAL PRIMARY KEY,
    uuid       UUID NOT NULL DEFAULT gen_random_uuid() CONSTRAINT uq_organizacion_uuid UNIQUE,   -- identificador público (lo ve la API); no se cambia
    slug         CITEXT NOT NULL,
    nombre       TEXT   NOT NULL,
    ruc          TEXT   NOT NULL,
    tipo         TEXT   NOT NULL CONSTRAINT ck_organizacion_tipo CHECK (tipo IN ('serlogin','segurimax','cliente')),
    estado       TEXT   NOT NULL DEFAULT 'activa'
                        CONSTRAINT ck_organizacion_estado CHECK (estado IN ('activa','suspendida','baja')),
    pais         CHAR(2) NOT NULL DEFAULT 'EC',
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at   TIMESTAMPTZ
);
-- Únicos solo entre las activas: una organización dada de baja libera su slug y su RUC.
CREATE UNIQUE INDEX uq_organizacion_slug ON central.organizacion(slug) WHERE deleted_at IS NULL;
CREATE UNIQUE INDEX uq_organizacion_ruc  ON central.organizacion(pais, ruc) WHERE deleted_at IS NULL;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.organizacion
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- La persona es única en todo el sistema. Sus cuentas en las organizaciones (usuario) cuelgan de ella.
CREATE TABLE central.persona (
    persona_id     BIGSERIAL PRIMARY KEY,
    uuid       UUID NOT NULL DEFAULT gen_random_uuid() CONSTRAINT uq_persona_uuid UNIQUE,   -- identificador público (lo ve la API); no se cambia
    tipo_documento TEXT   NOT NULL CONSTRAINT ck_persona_tipo_documento CHECK (tipo_documento IN ('cedula','ruc','pasaporte')),
    documento      TEXT   NOT NULL,
    nombres        TEXT   NOT NULL,
    email          CITEXT NOT NULL,
    email_verificado_en TIMESTAMPTZ,   -- cuándo se comprobó que el correo es de la persona; se borra si lo cambia
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at     TIMESTAMPTZ
);
-- Únicos solo entre las activas: una persona dada de baja libera su documento y su correo.
CREATE UNIQUE INDEX uq_persona_documento ON central.persona(tipo_documento, documento) WHERE deleted_at IS NULL;
CREATE UNIQUE INDEX uq_persona_email     ON central.persona(email) WHERE deleted_at IS NULL;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.persona
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Cambiar el correo deja de estar verificado: hay que verificar el nuevo.
CREATE OR REPLACE FUNCTION central.trg_persona_email_cambio()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    NEW.email_verificado_en := NULL;
    RETURN NEW;
END;
$$;
CREATE TRIGGER email_cambio BEFORE UPDATE OF email ON central.persona
    FOR EACH ROW WHEN (NEW.email IS DISTINCT FROM OLD.email) EXECUTE FUNCTION central.trg_persona_email_cambio();

-- Una cuenta = una persona en una organización. La persona puede tener cuentas en varias organizaciones.
CREATE TABLE central.usuario (
    usuario_id       BIGSERIAL PRIMARY KEY,
    uuid       UUID NOT NULL DEFAULT gen_random_uuid() CONSTRAINT uq_usuario_uuid UNIQUE,   -- identificador público (lo ve la API); no se cambia
    persona_id       BIGINT NOT NULL REFERENCES central.persona(persona_id),
    org_id           BIGINT NOT NULL REFERENCES central.organizacion(org_id),
    empleado_id      BIGINT,  -- gancho RRHH
    estado           TEXT   NOT NULL DEFAULT 'activo'
                            CONSTRAINT ck_usuario_estado CHECK (estado IN ('activo','inactivo','bloqueado')),
    -- Las aplicaciones rechazan los tokens emitidos ANTES de esta fecha. Se actualiza sola cuando
    -- el usuario deja de estar activo (baja de un empleado): ver trg_usuario_baja.
    tokens_validos_desde TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at       TIMESTAMPTZ
);
CREATE INDEX ix_usuario_org ON central.usuario(org_id);
CREATE UNIQUE INDEX uq_usuario_persona_org ON central.usuario(persona_id, org_id) WHERE deleted_at IS NULL;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.usuario
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE central.credencial (
    credencial_id  BIGSERIAL PRIMARY KEY,
    persona_id     BIGINT NOT NULL REFERENCES central.persona(persona_id),   -- una contraseña por persona, sirve en todas sus cuentas
    hash_password  TEXT   NOT NULL,
    activo         BOOLEAN NOT NULL DEFAULT TRUE,
    -- política de contraseñas: cuándo se cambió, si hay que cambiarla al entrar (temporal o de invitación) y los intentos fallidos
    -- seguidos con el bloqueo que provocan. Solo cambian con app.clave_cambiar, app.login_fallido y app.login_exitoso.
    cambiada_en    TIMESTAMPTZ NOT NULL DEFAULT now(),
    debe_cambiar   BOOLEAN NOT NULL DEFAULT FALSE,
    intentos_fallidos INT NOT NULL DEFAULT 0 CONSTRAINT ck_credencial_intentos CHECK (intentos_fallidos >= 0),
    bloqueada_hasta   TIMESTAMPTZ,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_credencial_persona UNIQUE (persona_id)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.credencial
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE central.cat_tipo_token_accion (
    codigo TEXT PRIMARY KEY,
    nombre TEXT NOT NULL,
    orden  SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT TRUE
);
INSERT INTO central.cat_tipo_token_accion (codigo, nombre, orden) VALUES
    ('recuperacion', 'Recuperar la contraseña', 1), ('verificacion_email', 'Verificar el correo', 2), ('invitacion', 'Invitación a crear la contraseña', 3);

-- Contraseñas anteriores de una persona (solo su huella), para que no se repitan. La API compara la contraseña nueva con las últimas
-- (app.clave_historial) antes de cambiarla. Solo las funciones de CENTRAL la leen y la escriben.
CREATE TABLE central.credencial_historial (
    historial_id  BIGSERIAL PRIMARY KEY,
    persona_id    BIGINT NOT NULL REFERENCES central.persona(persona_id),
    hash_password TEXT NOT NULL,
    creada_en     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_credencial_historial_persona ON central.credencial_historial(persona_id, creada_en DESC);

-- Enlaces de un solo uso que se mandan por correo: recuperar la contraseña, verificar el correo, invitar a una persona. Solo se guarda
-- la huella del valor. Vive pocas horas como máximo y un token nuevo del mismo tipo anula el anterior (app.token_accion_crear / _canjear).
CREATE TABLE central.token_accion (
    token_id      BIGSERIAL PRIMARY KEY,
    persona_id    BIGINT NOT NULL REFERENCES central.persona(persona_id),
    tipo          TEXT   NOT NULL REFERENCES central.cat_tipo_token_accion(codigo),
    valor_hash    TEXT   NOT NULL,
    email_destino CITEXT NOT NULL,   -- el correo al que se mandó: si la persona lo cambia después, el enlace viejo no verifica el nuevo
    expira_en     TIMESTAMPTZ NOT NULL,
    usado_en      TIMESTAMPTZ,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_token_accion_vida CHECK (expira_en <= created_at + interval '24 hours'),
    CONSTRAINT uq_token_accion_valor UNIQUE (valor_hash)
);
CREATE INDEX ix_token_accion_persona_id ON central.token_accion(persona_id);
CREATE INDEX ix_token_accion_tipo ON central.token_accion(tipo);

-- Segundo factor de autenticación (TOTP, el código de 6 dígitos de una aplicación del celular). El secreto se guarda CIFRADO por la
-- API con una clave que no está en la base. Un factor nace sin confirmar y se confirma cuando la persona demuestra un código correcto.
-- Solo la propia persona (o la plataforma, para ayudarla a recuperarlo) lo ve y lo cambia; el rol de la API trabaja bajo ese contexto.
CREATE TABLE central.factor_mfa (
    factor_id       BIGSERIAL PRIMARY KEY,
    persona_id      BIGINT NOT NULL REFERENCES central.persona(persona_id),
    tipo            TEXT   NOT NULL DEFAULT 'totp' CONSTRAINT ck_factor_mfa_tipo CHECK (tipo IN ('totp')),
    nombre          TEXT   NOT NULL DEFAULT 'Aplicación de autenticación',
    secreto_cifrado TEXT   NOT NULL,
    confirmado_en   TIMESTAMPTZ,   -- vacío = todavía no demostró tenerlo: no cuenta como segundo factor
    ultimo_paso     BIGINT,        -- el último intervalo de 30 s aceptado: un código ya usado no sirve otra vez (UPDATE ... WHERE ultimo_paso < paso)
    activo          BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- un solo factor activo por persona
CREATE UNIQUE INDEX uq_factor_mfa_activo ON central.factor_mfa(persona_id) WHERE activo;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.factor_mfa
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Códigos de respaldo de un solo uso, por si la persona pierde el celular. Solo se guarda su huella.
CREATE TABLE central.mfa_codigo_recuperacion (
    codigo_id   BIGSERIAL PRIMARY KEY,
    persona_id  BIGINT NOT NULL REFERENCES central.persona(persona_id),
    codigo_hash TEXT   NOT NULL,
    usado_en    TIMESTAMPTZ,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_mfa_recuperacion UNIQUE (persona_id, codigo_hash)
);

-- ¿Tiene la persona un segundo factor activo y confirmado? Función de la base (definer) para que la revisión de accesos pueda mostrarlo
-- sin dar a los administradores de una organización el secreto de nadie.
CREATE OR REPLACE FUNCTION app.mfa_activa(p_persona_id bigint) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT EXISTS (SELECT 1 FROM central.factor_mfa WHERE persona_id = p_persona_id AND activo AND confirmado_en IS NOT NULL)
$$;

-- Catálogos paramétricos de las aplicaciones: tablas propias en vez de texto libre o números mágicos.
-- Cada fila tiene un código estable (lo que se guarda en las otras tablas) y un nombre para mostrar.
CREATE TABLE central.cat_tipo_aplicacion (
    codigo TEXT PRIMARY KEY,
    nombre TEXT NOT NULL,
    orden  SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT TRUE
);
CREATE TABLE central.cat_criticidad (
    codigo TEXT PRIMARY KEY,
    nombre TEXT NOT NULL,
    orden  SMALLINT NOT NULL,   -- 1 = la que se atiende y se revisa primero
    activo BOOLEAN NOT NULL DEFAULT TRUE
);
CREATE TABLE central.cat_estado_aplicacion (
    codigo TEXT PRIMARY KEY,
    nombre TEXT NOT NULL,
    orden  SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT TRUE
);
CREATE TABLE central.cat_entorno (
    codigo TEXT PRIMARY KEY,
    nombre TEXT NOT NULL,
    orden  SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT TRUE
);
CREATE TABLE central.cat_estado_version (
    codigo TEXT PRIMARY KEY,
    nombre TEXT NOT NULL,
    orden  SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT TRUE
);
INSERT INTO central.cat_estado_version (codigo, nombre, orden) VALUES ('vigente', 'Vigente', 1), ('obsoleta', 'Obsoleta', 2), ('bloqueada', 'Bloqueada', 3);
CREATE TABLE central.cat_tipo_evento (
    codigo TEXT PRIMARY KEY,
    nombre TEXT NOT NULL,
    orden  SMALLINT NOT NULL,
    activo BOOLEAN NOT NULL DEFAULT TRUE
);
INSERT INTO central.cat_tipo_evento (codigo, nombre, orden) VALUES
    ('login', 'Inicio de sesión', 1), ('login_fallido', 'Intento de inicio de sesión fallido', 2), ('logout', 'Cierre de sesión', 3),
    ('renovacion', 'Renovación de la sesión', 4), ('cambio_clave', 'Cambio de contraseña', 5), ('bloqueo', 'Cuenta bloqueada', 6),
    ('desbloqueo', 'Cuenta desbloqueada', 7), ('mfa_fallido', 'Segundo factor fallido', 8), ('otro', 'Otro evento', 9),
    ('mfa_activado', 'Segundo factor activado', 10), ('mfa_desactivado', 'Segundo factor desactivado', 11);
INSERT INTO central.cat_tipo_aplicacion (codigo, nombre, orden) VALUES
    ('web', 'Aplicación web', 1), ('movil', 'Aplicación móvil', 2), ('escritorio', 'Aplicación de escritorio', 3),
    ('api_servicio', 'API o servicio', 4), ('lotes', 'Proceso por lotes', 5);
INSERT INTO central.cat_criticidad (codigo, nombre, orden) VALUES ('alta', 'Alta', 1), ('media', 'Media', 2), ('baja', 'Baja', 3);
INSERT INTO central.cat_estado_aplicacion (codigo, nombre, orden) VALUES
    ('desarrollo', 'En desarrollo', 1), ('produccion', 'En producción', 2), ('retiro', 'En retiro', 3), ('baja', 'Dada de baja', 4);
INSERT INTO central.cat_entorno (codigo, nombre, orden) VALUES ('desarrollo', 'Desarrollo', 1), ('pruebas', 'Pruebas', 2), ('produccion', 'Producción', 3);

-- Catálogo de aplicaciones: cada sistema que usa CENTRAL, descrito con datos propios. La aplicación es única;
-- sus credenciales OAuth (una por entorno) están en oauth.credencial_cliente. Es del catálogo de la plataforma,
-- no de una organización cliente. No se borra: la baja es el estado «baja».
CREATE TABLE central.aplicacion (
    app_id           BIGSERIAL PRIMARY KEY,
    uuid       UUID NOT NULL DEFAULT gen_random_uuid() CONSTRAINT uq_aplicacion_uuid UNIQUE,   -- identificador público (lo ve la API); no se cambia
    codigo           TEXT NOT NULL CONSTRAINT ck_aplicacion_codigo CHECK (codigo ~ '^[a-z][a-z0-9-]*$'),
    nombre           TEXT NOT NULL,
    descripcion      TEXT,
    tipo             TEXT NOT NULL REFERENCES central.cat_tipo_aplicacion(codigo),
    criticidad       TEXT NOT NULL DEFAULT 'media'      REFERENCES central.cat_criticidad(codigo),
    estado           TEXT NOT NULL DEFAULT 'desarrollo' REFERENCES central.cat_estado_aplicacion(codigo),
    area_responsable TEXT NOT NULL CONSTRAINT ck_aplicacion_area CHECK (btrim(area_responsable) <> ''),
    contacto_tecnico CITEXT NOT NULL CONSTRAINT ck_aplicacion_contacto CHECK (contacto_tecnico ~ '^[^@[:space:]]+@[^@[:space:]]+$'),
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_aplicacion_codigo UNIQUE (codigo)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.aplicacion
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Versiones de una aplicación (2.4.1 = mayor.menor.parche). El estado dice qué hacer con quien la usa: vigente (sigue),
-- obsoleta (funciona pero conviene actualizar) o bloqueada (no debe usarse). No se borran: se bloquean.
CREATE TABLE central.aplicacion_version (
    version_id   BIGSERIAL PRIMARY KEY,
    app_id       BIGINT NOT NULL REFERENCES central.aplicacion(app_id),
    mayor        INT NOT NULL CONSTRAINT ck_version_mayor CHECK (mayor >= 0),
    menor        INT NOT NULL CONSTRAINT ck_version_menor CHECK (menor >= 0),
    parche       INT NOT NULL CONSTRAINT ck_version_parche CHECK (parche >= 0),
    version      TEXT GENERATED ALWAYS AS (mayor::text || '.' || menor::text || '.' || parche::text) STORED,
    estado       TEXT NOT NULL DEFAULT 'vigente' REFERENCES central.cat_estado_version(codigo),
    publicada_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    notas        TEXT,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_aplicacion_version UNIQUE (app_id, mayor, menor, parche),
    CONSTRAINT uq_aplicacion_version_pk UNIQUE (app_id, version_id)   -- destino de las claves foráneas compuestas
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.aplicacion_version
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Política de actualización de la aplicación: desde qué versión se la soporta y si quien tenga una menor está obligado a
-- actualizar (app.version_evaluar da la respuesta para una versión concreta).
ALTER TABLE central.aplicacion
    ADD COLUMN version_minima_id BIGINT,
    ADD COLUMN actualizacion_obligatoria BOOLEAN NOT NULL DEFAULT FALSE,
    ADD CONSTRAINT fk_aplicacion_version_minima FOREIGN KEY (app_id, version_minima_id) REFERENCES central.aplicacion_version(app_id, version_id),
    ADD CONSTRAINT ck_aplicacion_obligatoria CHECK (NOT actualizacion_obligatoria OR version_minima_id IS NOT NULL);

-- Versión del catálogo de permisos de una aplicación: un número y la fecha en que se publicó. Qué permisos tenía cada
-- versión sale de la vigencia de los permisos (v_catalogo_permiso); entre dos versiones, la diferencia es qué cambió.
CREATE TABLE central.catalogo_version (
    catalogo_version_id BIGSERIAL PRIMARY KEY,
    app_id       BIGINT NOT NULL REFERENCES central.aplicacion(app_id),
    numero       INT NOT NULL CONSTRAINT ck_catalogo_numero CHECK (numero > 0),
    publicada_en TIMESTAMPTZ NOT NULL DEFAULT now(),
    notas        TEXT,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_catalogo_version UNIQUE (app_id, numero)
);

CREATE TABLE central.modulo (
    modulo_id  BIGSERIAL PRIMARY KEY,
    app_id     BIGINT NOT NULL CONSTRAINT fk_modulo_aplicacion REFERENCES central.aplicacion(app_id),   -- la aplicación dueña de este catálogo
    -- NULL = módulo; con valor = submódulo de ese módulo (de la misma aplicación). Dos niveles: módulo y submódulo.
    modulo_padre_id BIGINT,
    -- módulo: inventario · submódulo: inventario.compras (el código del módulo, un punto y el del submódulo)
    codigo     TEXT NOT NULL CONSTRAINT ck_modulo_codigo CHECK (codigo ~ '^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)?$'),
    nombre     TEXT NOT NULL,
    descripcion TEXT,
    activo     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_modulo_codigo UNIQUE (codigo),
    CONSTRAINT uq_modulo_app_pk UNIQUE (app_id, modulo_id),   -- destino de fk_modulo_padre
    CONSTRAINT fk_modulo_padre FOREIGN KEY (app_id, modulo_padre_id) REFERENCES central.modulo(app_id, modulo_id),
    -- tiene padre si y solo si su código tiene punto
    CONSTRAINT ck_modulo_nivel CHECK ((modulo_padre_id IS NULL) = (position('.' IN codigo) = 0))
);
CREATE INDEX ix_modulo_padre ON central.modulo(modulo_padre_id) WHERE modulo_padre_id IS NOT NULL;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.modulo
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

CREATE TABLE central.accion (
    accion_id  BIGSERIAL PRIMARY KEY,
    modulo_id  BIGINT NOT NULL REFERENCES central.modulo(modulo_id),
    codigo     TEXT   NOT NULL,
    nombre     TEXT   NOT NULL,
    descripcion TEXT,
    activo     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_accion_codigo UNIQUE (modulo_id, codigo),
    CONSTRAINT uq_accion_modulo_pk UNIQUE (modulo_id, accion_id)   -- destino de fk_permiso_accion
);

-- Jerarquía de módulos. Los permisos se piden sobre el nivel fino: un módulo con submódulos solo los agrupa
-- (sus acciones y permisos están en los submódulos) y uno sin submódulos, como «reportes», funciona directo.
--   * Un submódulo cuelga de un módulo (no de otro submódulo): solo dos niveles.
--   * Su código empieza con el del módulo: inventario.compras cuelga de inventario.
--   * Un módulo que ya tiene acciones no puede recibir submódulos.
CREATE OR REPLACE FUNCTION central.trg_modulo_jerarquia()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_padre central.modulo;
BEGIN
    SELECT * INTO v_padre FROM central.modulo WHERE modulo_id = NEW.modulo_padre_id;
    IF v_padre.modulo_padre_id IS NOT NULL THEN
        RAISE EXCEPTION 'Un submódulo no tiene submódulos: la jerarquía es de dos niveles (módulo y submódulo)';
    END IF;
    IF split_part(NEW.codigo, '.', 1) <> v_padre.codigo THEN
        RAISE EXCEPTION 'El código de un submódulo empieza con el de su módulo (%.)', v_padre.codigo;
    END IF;
    IF EXISTS (SELECT 1 FROM central.accion WHERE modulo_id = v_padre.modulo_id) THEN
        RAISE EXCEPTION 'El módulo % ya tiene acciones: un módulo con submódulos solo agrupa, sus acciones van en los submódulos', v_padre.codigo;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER jerarquia BEFORE INSERT OR UPDATE OF modulo_padre_id, codigo ON central.modulo
    FOR EACH ROW WHEN (NEW.modulo_padre_id IS NOT NULL) EXECUTE FUNCTION central.trg_modulo_jerarquia();

-- El código de un módulo es parte del código de sus permisos y de los de sus submódulos, que son un contrato
-- con las aplicaciones: una vez creado, no se cambia.
CREATE OR REPLACE FUNCTION central.trg_modulo_codigo_fijo()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'El código de un módulo no se cambia (%): forma parte del código de sus permisos', OLD.codigo;
END;
$$;
CREATE TRIGGER codigo_fijo BEFORE UPDATE OF codigo ON central.modulo
    FOR EACH ROW WHEN (NEW.codigo <> OLD.codigo) EXECUTE FUNCTION central.trg_modulo_codigo_fijo();

-- Las acciones solo se definen en módulos sin submódulos.
CREATE OR REPLACE FUNCTION central.trg_accion_hoja()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM central.modulo WHERE modulo_padre_id = NEW.modulo_id) THEN
        RAISE EXCEPTION 'Este módulo tiene submódulos: sus acciones se definen en ellos';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER solo_hoja BEFORE INSERT OR UPDATE OF modulo_id ON central.accion
    FOR EACH ROW EXECUTE FUNCTION central.trg_accion_hoja();

CREATE TABLE central.permiso (
    permiso_id BIGSERIAL PRIMARY KEY,
    modulo_id  BIGINT NOT NULL,
    accion_id  BIGINT NOT NULL,
    -- la aplicación del permiso es la de su módulo; la pone el trigger permiso_contrato
    app_id     BIGINT NOT NULL,
    -- Contrato con las aplicaciones: recurso:acción (compras:leer, inventario.compras:leer). No cambia.
    codigo     TEXT   NOT NULL CONSTRAINT ck_permiso_codigo CHECK (codigo ~ '^[a-z][a-z0-9_.]*:[a-z][a-z0-9_]*$'),
    descripcion TEXT NOT NULL CONSTRAINT ck_permiso_descripcion CHECK (btrim(descripcion) <> ''),   -- catálogo documentado: qué permite este permiso
    -- un permiso no se borra: se retira poniéndole fecha a vigente_hasta, y deja de dar acceso y de salir en las versiones nuevas
    vigente_desde TIMESTAMPTZ NOT NULL DEFAULT now(),
    vigente_hasta TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_permiso_vigencia CHECK (vigente_hasta IS NULL OR vigente_hasta >= vigente_desde),
    CONSTRAINT uq_permiso_codigo UNIQUE (codigo),
    CONSTRAINT uq_permiso_app_pk UNIQUE (app_id, permiso_id),   -- destino de fk_rol_permiso_permiso
    -- y no se puede mover un módulo con permisos a otra aplicación
    CONSTRAINT fk_permiso_modulo FOREIGN KEY (app_id, modulo_id) REFERENCES central.modulo(app_id, modulo_id),
    -- la acción debe ser del módulo del permiso; también garantiza que el módulo exista
    CONSTRAINT fk_permiso_accion FOREIGN KEY (modulo_id, accion_id) REFERENCES central.accion(modulo_id, accion_id)
);
CREATE INDEX ix_permiso_modulo_accion ON central.permiso(modulo_id, accion_id);

-- El código de un permiso es siempre módulo:acción y, una vez creado, no se cambia: las
-- aplicaciones lo usan como contrato y renombrarlo las rompería.
CREATE OR REPLACE FUNCTION central.trg_permiso_contrato()
RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE v_esperado text;
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.codigo <> OLD.codigo THEN
        RAISE EXCEPTION 'El código de un permiso es un contrato con las aplicaciones y no se cambia (%)', OLD.codigo;
    END IF;
    SELECT m.codigo || ':' || a.codigo INTO v_esperado
      FROM central.accion a JOIN central.modulo m ON m.modulo_id = a.modulo_id WHERE a.accion_id = NEW.accion_id;
    IF v_esperado IS NOT NULL AND NEW.codigo <> v_esperado THEN
        RAISE EXCEPTION 'El permiso debe llamarse % (módulo:acción), no %', v_esperado, NEW.codigo;
    END IF;
    -- la aplicación del permiso es la de su módulo: no la pone quien lo crea
    NEW.app_id := (SELECT app_id FROM central.modulo WHERE modulo_id = NEW.modulo_id);
    RETURN NEW;
END;
$$;
CREATE TRIGGER permiso_contrato BEFORE INSERT OR UPDATE ON central.permiso
    FOR EACH ROW EXECUTE FUNCTION central.trg_permiso_contrato();

CREATE TABLE central.rol (
    rol_id     BIGSERIAL PRIMARY KEY,
    uuid       UUID NOT NULL DEFAULT gen_random_uuid() CONSTRAINT uq_rol_uuid UNIQUE,   -- identificador público (lo ve la API); no se cambia
    org_id     BIGINT REFERENCES central.organizacion(org_id),  -- NULL = rol global
    -- aplicación -> rol -> permiso: cada rol es de una aplicación y solo reúne permisos de esa aplicación
    app_id     BIGINT NOT NULL REFERENCES central.aplicacion(app_id),
    nombre     TEXT   NOT NULL,
    descripcion TEXT,
    activo     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- sin NULLS NOT DISTINCT, dos roles globales (org_id NULL) podrían llamarse igual
    CONSTRAINT uq_rol_nombre UNIQUE NULLS NOT DISTINCT (org_id, app_id, nombre),
    CONSTRAINT uq_rol_app_pk UNIQUE (app_id, rol_id)   -- destino de fk_rol_permiso_rol
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.rol
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Las asignaciones (qué permisos tiene un rol y qué roles tiene un usuario) no se borran (sus claves foráneas no son en
-- cascada: no se puede borrar un rol, un permiso o un usuario que las tenga): se cierran poniéndole fecha
-- a vigente_hasta, y así se puede saber qué acceso había en cualquier fecha (v_permiso_historial). otorgado_por es
-- quien hizo la asignación (el usuario del contexto de la petición; vacío en seeds y migraciones).
CREATE TABLE central.rol_permiso (
    rol_permiso_id BIGSERIAL PRIMARY KEY,
    rol_id     BIGINT NOT NULL,
    permiso_id BIGINT NOT NULL,
    app_id     BIGINT NOT NULL,   -- la aplicación del rol y del permiso: la base exige que sea la misma
    vigente_desde TIMESTAMPTZ NOT NULL DEFAULT now(),
    vigente_hasta TIMESTAMPTZ,
    otorgado_por  BIGINT REFERENCES central.usuario(usuario_id) DEFAULT app.usuario_actual(),
    CONSTRAINT fk_rol_permiso_rol     FOREIGN KEY (app_id, rol_id)     REFERENCES central.rol(app_id, rol_id),
    CONSTRAINT fk_rol_permiso_permiso FOREIGN KEY (app_id, permiso_id) REFERENCES central.permiso(app_id, permiso_id),
    CONSTRAINT ck_rol_permiso_vigencia CHECK (vigente_hasta IS NULL OR vigente_hasta >= vigente_desde)
);
-- una sola asignación vigente por par: tras cerrarla se puede volver a asignar
CREATE UNIQUE INDEX uq_rol_permiso_vigente ON central.rol_permiso(rol_id, permiso_id) WHERE vigente_hasta IS NULL;

CREATE TABLE central.usuario_rol (
    usuario_rol_id BIGSERIAL PRIMARY KEY,
    usuario_id BIGINT NOT NULL REFERENCES central.usuario(usuario_id),
    rol_id     BIGINT NOT NULL REFERENCES central.rol(rol_id),
    vigente_desde TIMESTAMPTZ NOT NULL DEFAULT now(),
    vigente_hasta TIMESTAMPTZ,
    otorgado_por  BIGINT REFERENCES central.usuario(usuario_id) DEFAULT app.usuario_actual(),
    CONSTRAINT ck_usuario_rol_vigencia CHECK (vigente_hasta IS NULL OR vigente_hasta >= vigente_desde)
);
CREATE UNIQUE INDEX uq_usuario_rol_vigente ON central.usuario_rol(usuario_id, rol_id) WHERE vigente_hasta IS NULL;

CREATE TABLE central.dispositivo (
    dispositivo_id BIGSERIAL PRIMARY KEY,
    usuario_id     BIGINT NOT NULL REFERENCES central.usuario(usuario_id) ON DELETE CASCADE,
    plataforma     TEXT NOT NULL CONSTRAINT ck_dispositivo_plataforma CHECK (plataforma IN ('ios','android','web')),
    push_token     TEXT NOT NULL,
    activo         BOOLEAN NOT NULL DEFAULT TRUE,
    ultimo_uso     TIMESTAMPTZ,
    revocado_en    TIMESTAMPTZ,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_dispositivo_revocado CHECK (revocado_en IS NULL OR NOT activo),
    CONSTRAINT uq_dispositivo_token UNIQUE (plataforma, push_token)
);
CREATE INDEX ix_dispositivo_usuario ON central.dispositivo(usuario_id);

-- Límites de los parámetros de seguridad, que ni una organización puede saltarse. Una función en vez de un CHECK largo: para
-- agregar un parámetro basta reemplazar esta función. Los parámetros que no están en la lista no tienen límite.
--   token de acceso 5 a 15 minutos (más corto no sirve y más largo deja una baja abierta demasiado tiempo), refresh token 1 a 90 días,
--   caché de permisos 0 a 300 segundos, intentos de contraseña 3 a 10, bloqueo 1 a 1440 minutos, largo mínimo de contraseña 8 a 128,
--   contraseñas anteriores que no se pueden repetir 0 a 24, y horas que dura una sesión de inicio de sesión 1 a 720.
CREATE OR REPLACE FUNCTION central.parametro_valido(p_clave text, p_valor text) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $$
  WITH l AS (SELECT v.minimo, v.maximo FROM (VALUES
      ('token_acceso_minutos', 5, 15), ('refresh_dias', 1, 90), ('cache_permisos_segundos', 0, 300),
      ('login_intentos_max', 3, 10), ('login_bloqueo_minutos', 1, 1440), ('clave_largo_minimo', 8, 128), ('clave_historial', 0, 24), ('sesion_horas', 1, 720)
  ) AS v(clave, minimo, maximo) WHERE v.clave = p_clave)
  SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM l) THEN TRUE
              WHEN p_valor !~ '^[0-9]{1,9}$' THEN FALSE
              ELSE p_valor::int BETWEEN (SELECT minimo FROM l) AND (SELECT maximo FROM l) END
$$;

CREATE TABLE central.parametro_config (
    param_id   BIGSERIAL PRIMARY KEY,
    org_id     BIGINT REFERENCES central.organizacion(org_id),
    clave      TEXT NOT NULL,
    valor      TEXT NOT NULL,
    tipo_valor TEXT NOT NULL CONSTRAINT ck_parametro_tipo CHECK (tipo_valor IN ('string','int','decimal','bool','json')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- límites de seguridad que ni una organización puede saltarse (ver central.parametro_valido)
    CONSTRAINT ck_parametro_limites CHECK (central.parametro_valido(clave, valor)),
    CONSTRAINT uq_parametro_clave UNIQUE NULLS NOT DISTINCT (org_id, clave)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.parametro_config
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Bitácora de sesión: inicios y cierres de sesión, intentos fallidos, bloqueos, cambios de contraseña. Lo escribe el servicio de autenticación de CENTRAL; es el registro que se audita y que alimenta
-- la revisión de accesos. Se escribe con app.evento_registrar.
CREATE TABLE central.usuario_evento (
    evento_id   BIGSERIAL PRIMARY KEY,
    usuario_id  BIGINT REFERENCES central.usuario(usuario_id),   -- vacío en un intento fallido de alguien no identificado
    tipo        TEXT NOT NULL REFERENCES central.cat_tipo_evento(codigo),
    app_id      BIGINT REFERENCES central.aplicacion(app_id),    -- en qué aplicación ocurrió
    sesion_id   UUID,                                            -- la sesión de inicio de sesión (oauth.sesion); su clave foránea se agrega más abajo
    descripcion TEXT,
    ip          INET,
    user_agent  TEXT,
    creado_en   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_usuario_evento_usuario ON central.usuario_evento(usuario_id, creado_en DESC);

CREATE TABLE central.audit_log (
    audit_id      BIGSERIAL PRIMARY KEY,
    org_id        BIGINT REFERENCES central.organizacion(org_id),
    usuario_id    BIGINT REFERENCES central.usuario(usuario_id),
    entidad       TEXT NOT NULL,   -- esquema.tabla
    entidad_id    BIGINT,
    accion        TEXT NOT NULL CONSTRAINT ck_audit_accion CHECK (accion IN ('insert','update','delete','login','logout','otro')),
    datos_antes   JSONB,
    datos_despues JSONB,
    ip            INET,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_audit_org_fecha ON central.audit_log(org_id, created_at DESC);
CREATE INDEX ix_audit_entidad   ON central.audit_log(entidad, entidad_id);

-- Auditoría de identidad: quién creó o cambió organizaciones, usuarios, roles y permisos.
-- Auditoría automática. Se engancha a las tablas sensibles al final del archivo:
--   CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON <tabla>
--       FOR EACH ROW EXECUTE FUNCTION central.trg_auditar('<columna pk>');
-- Guarda la fila antes y después, sin secretos, con la organización y el usuario del contexto.
CREATE OR REPLACE FUNCTION central.trg_auditar()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
DECLARE
    c_secretos CONSTANT text[] := ARRAY['hash_password','token_cifrado','client_secret_hash','valor_hash','secreto_cifrado','codigo_hash','clave_privada_cifrada','push_token'];
    -- cambios que no son un cambio «de verdad»: contadores que sube cada intento o cada código usado; la bitácora de sesión ya los anota
    c_ruido CONSTANT text[] := ARRAY['updated_at','intentos_fallidos','bloqueada_hasta','ultimo_paso','ultimo_uso_en'];
    v_antes jsonb; v_despues jsonb; v_fila jsonb; v_id bigint;
BEGIN
    IF TG_OP <> 'INSERT' THEN v_antes   := to_jsonb(OLD) - c_secretos; END IF;
    IF TG_OP <> 'DELETE' THEN v_despues := to_jsonb(NEW) - c_secretos; END IF;
    IF TG_OP = 'UPDATE' AND (v_antes - c_ruido) = (v_despues - c_ruido) THEN
        RETURN NULL;   -- nada cambió de verdad
    END IF;
    v_fila := coalesce(v_despues, v_antes);
    -- la clave puede no ser numérica (token_revocado usa el jti): entonces entidad_id queda vacío y el dato va en la fila
    v_id := CASE WHEN (v_fila ->> TG_ARGV[0]) ~ '^[0-9]+$' THEN (v_fila ->> TG_ARGV[0])::bigint END;
    INSERT INTO central.audit_log(org_id, usuario_id, entidad, entidad_id, accion, datos_antes, datos_despues)
    VALUES (coalesce((v_fila ->> 'org_id')::bigint, CASE WHEN TG_TABLE_NAME = 'organizacion' THEN v_id END,
                     -- tablas hijas del usuario: la organización es la de ese usuario
                     (SELECT org_id FROM central.usuario WHERE usuario_id = (v_fila ->> 'usuario_id')::bigint),
                     -- persona, credencial y catálogos no tienen organización: se anota la de quien hizo el cambio
                     app.org_actual()),
            -- solo si el usuario del contexto existe: la auditoría nunca debe tumbar la operación
            (SELECT usuario_id FROM central.usuario WHERE usuario_id = app.usuario_actual()),
            TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME, v_id, lower(TG_OP), v_antes, v_despues);
    RETURN NULL;
END;
$$;

DO $$
DECLARE t record;
BEGIN
    FOR t IN SELECT * FROM (VALUES
        ('central','organizacion','org_id'), ('central','persona','persona_id'), ('central','usuario','usuario_id'), ('central','credencial','credencial_id'),
        ('central','rol','rol_id'), ('central','rol_permiso','rol_permiso_id'), ('central','usuario_rol','usuario_rol_id'),
        ('central','parametro_config','param_id')
    ) AS v(esquema, tabla, pk)
    LOOP
        EXECUTE format('CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON %I.%I FOR EACH ROW EXECUTE FUNCTION central.trg_auditar(%L)',
                       t.esquema, t.tabla, t.pk);
    END LOOP;
END $$;

-- =====================================================================
-- MÓDULO OAUTH
-- =====================================================================

-- Una redirect_uri válida es HTTPS, sin espacios, sin fragmento (#) y sin comodines (*).
CREATE OR REPLACE FUNCTION oauth.redirect_uris_validas(p_uris text[]) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $$
    SELECT coalesce(bool_and(u ~ '^https://[^[:space:]#*]+$'), TRUE) FROM unnest(p_uris) AS u
$$;

CREATE TABLE oauth.credencial_cliente (
    cliente_id         BIGSERIAL PRIMARY KEY,
    -- una aplicación tiene una credencial por entorno (desarrollo, pruebas, producción), cada una con su
    -- client_id, su secreto y sus redirect_uri: lo que se filtra de un entorno no abre otro
    app_id             BIGINT NOT NULL REFERENCES central.aplicacion(app_id),
    entorno            TEXT   NOT NULL REFERENCES central.cat_entorno(codigo),
    -- qué versión de la aplicación está desplegada en este entorno
    version_desplegada_id BIGINT,
    client_id          TEXT NOT NULL,
    -- confidencial = puede guardar un secreto (un servidor) y lo tiene. Pública (app móvil, de escritorio, página sin servidor) = sin secreto:
    -- se protege con PKCE. Una cuenta de servicio es siempre confidencial.
    confidencial       BOOLEAN NOT NULL DEFAULT TRUE,
    client_secret_hash TEXT,
    nombre             TEXT NOT NULL,
    tipo               TEXT NOT NULL DEFAULT 'aplicacion' CONSTRAINT ck_cliente_tipo CHECK (tipo IN ('aplicacion','servicio')),
    grant_types        TEXT[] NOT NULL DEFAULT '{authorization_code,refresh_token}',
    scopes             TEXT[] NOT NULL DEFAULT '{}',
    -- las únicas direcciones a las que CENTRAL devuelve al usuario; se comparan EXACTAS, solo HTTPS
    redirect_uris      TEXT[] NOT NULL DEFAULT '{}'
                            CONSTRAINT ck_cliente_redirect_https CHECK (oauth.redirect_uris_validas(redirect_uris)),
    estado             TEXT NOT NULL DEFAULT 'activo'
                            CONSTRAINT ck_credencial_cliente_estado CHECK (estado IN ('activo','revocado')),
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    -- una cuenta de servicio (sistema a sistema) solo usa client_credentials: ni usuarios, ni redirect_uri, ni refresh;
    -- una aplicación de personas nunca usa client_credentials
    CONSTRAINT ck_cliente_servicio CHECK (CASE tipo WHEN 'servicio' THEN grant_types = '{client_credentials}' AND redirect_uris = '{}'
                                                    ELSE NOT 'client_credentials' = ANY (grant_types) END),
    CONSTRAINT ck_cliente_confidencial CHECK (confidencial = (client_secret_hash IS NOT NULL)),
    CONSTRAINT ck_cliente_publico CHECK (confidencial OR tipo = 'aplicacion'),
    CONSTRAINT uq_credencial_cliente_client_id UNIQUE (client_id),
    CONSTRAINT uq_credencial_cliente_entorno UNIQUE (app_id, entorno),
    CONSTRAINT fk_cliente_version FOREIGN KEY (app_id, version_desplegada_id) REFERENCES central.aplicacion_version(app_id, version_id)
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON oauth.credencial_cliente
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Reglas de una credencial frente a su aplicación: no puede estar activa si la aplicación está dada de baja, y una
-- redirect_uri no puede repetirse entre los entornos de una misma aplicación (si no, un código pedido en pruebas
-- podría canjearse contra producción).
CREATE OR REPLACE FUNCTION oauth.trg_cliente_validar()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.estado = 'activo' AND EXISTS (SELECT 1 FROM central.aplicacion WHERE app_id = NEW.app_id AND estado = 'baja') THEN
        RAISE EXCEPTION 'La aplicación está dada de baja: no se le puede activar una credencial';
    END IF;
    IF cardinality(NEW.redirect_uris) > 0 AND EXISTS (SELECT 1 FROM oauth.credencial_cliente
               WHERE app_id = NEW.app_id AND cliente_id <> NEW.cliente_id AND redirect_uris && NEW.redirect_uris) THEN
        RAISE EXCEPTION 'Una redirect_uri no puede repetirse entre los entornos de la misma aplicación';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER validar BEFORE INSERT OR UPDATE OF estado, redirect_uris, app_id ON oauth.credencial_cliente
    FOR EACH ROW EXECUTE FUNCTION oauth.trg_cliente_validar();

-- Sesión de inicio de sesión (SSO): la persona entra una vez y todas las aplicaciones comparten esa sesión. Los códigos de autorización
-- y los refresh tokens nacen de una sesión: cerrarla los invalida a todos (trigger sesion_revocada). La vida la fija sesion_horas.
-- La consulta de una sesión por su identificador (el de la cookie) es app.sesion_buscar; el resto, bajo el contexto de la persona.
CREATE TABLE oauth.sesion (
    sesion_id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    persona_id        BIGINT NOT NULL REFERENCES central.persona(persona_id),
    ip                INET,
    user_agent        TEXT,
    creada_en         TIMESTAMPTZ NOT NULL DEFAULT now(),
    ultimo_uso_en     TIMESTAMPTZ NOT NULL DEFAULT now(),
    expira_en         TIMESTAMPTZ NOT NULL,
    mfa_verificado_en TIMESTAMPTZ,   -- cuándo pasó el segundo factor en esta sesión; vacío = solo contraseña
    revocada_en       TIMESTAMPTZ,
    CONSTRAINT ck_sesion_vida CHECK (expira_en <= creada_en + interval '30 days')
);
CREATE INDEX ix_sesion_persona_id ON oauth.sesion(persona_id);

-- Cerrar una sesión cierra sus refresh tokens en la misma operación.
CREATE OR REPLACE FUNCTION oauth.trg_sesion_revocada()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    UPDATE oauth.refresh_token SET revocado = TRUE, revocado_en = now() WHERE sesion_id = NEW.sesion_id AND NOT revocado;
    RETURN NULL;
END;
$$;
CREATE TRIGGER sesion_revocada AFTER UPDATE OF revocada_en ON oauth.sesion
    FOR EACH ROW WHEN (NEW.revocada_en IS NOT NULL AND OLD.revocada_en IS NULL) EXECUTE FUNCTION oauth.trg_sesion_revocada();

-- Claves con las que CENTRAL firma los tokens (JWT). Una sola está activa y firma; las retiradas siguen publicándose hasta que venzan los
-- tokens que firmaron; las revocadas ya no se publican. La clave privada se guarda CIFRADA por la API con una clave que no está en la
-- base. Nadie la toca directo: solo app.clave_firma_activa, app.clave_firma_publicas y app.clave_firma_rotar.
CREATE TABLE oauth.clave_firma (
    clave_id              BIGSERIAL PRIMARY KEY,
    kid                   TEXT NOT NULL,   -- el identificador que va en el encabezado del token y en el JWKS
    algoritmo             TEXT NOT NULL DEFAULT 'ES256' CONSTRAINT ck_clave_firma_algoritmo CHECK (algoritmo IN ('ES256', 'RS256')),
    clave_publica         TEXT NOT NULL,
    clave_privada_cifrada TEXT NOT NULL,
    estado                TEXT NOT NULL DEFAULT 'activa' CONSTRAINT ck_clave_firma_estado CHECK (estado IN ('activa', 'retirada', 'revocada')),
    creada_en             TIMESTAMPTZ NOT NULL DEFAULT now(),
    retirada_en           TIMESTAMPTZ,
    CONSTRAINT uq_clave_firma_kid UNIQUE (kid),
    CONSTRAINT ck_clave_firma_retirada CHECK ((estado = 'activa') = (retirada_en IS NULL))
);
-- como mucho una clave activa
CREATE UNIQUE INDEX uq_clave_firma_activa ON oauth.clave_firma((TRUE)) WHERE estado = 'activa';

CREATE TABLE oauth.refresh_token (
    token_id    BIGSERIAL PRIMARY KEY,
    cliente_id  BIGINT NOT NULL REFERENCES oauth.credencial_cliente(cliente_id),
    usuario_id  BIGINT NOT NULL REFERENCES central.usuario(usuario_id),
    sesion_id   UUID REFERENCES oauth.sesion(sesion_id),   -- la sesión de inicio de sesión de la que nació (vacío en un cliente de servicio)
    valor_hash  TEXT NOT NULL,
    scopes      TEXT[] NOT NULL DEFAULT '{}',
    expira_en   TIMESTAMPTZ NOT NULL,
    revocado    BOOLEAN NOT NULL DEFAULT FALSE,
    revocado_en TIMESTAMPTZ,
    -- rotación: cada vez que se usa, queda «usado» y entrega uno nuevo de la misma familia
    familia_id      UUID NOT NULL DEFAULT gen_random_uuid(),
    usado_en        TIMESTAMPTZ,
    reemplazado_por BIGINT REFERENCES oauth.refresh_token(token_id),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_refresh_revocado CHECK (revocado = (revocado_en IS NOT NULL)),
    CONSTRAINT ck_refresh_reemplazo CHECK (reemplazado_por IS NULL OR usado_en IS NOT NULL),
    CONSTRAINT uq_refresh_token_valor UNIQUE (cliente_id, valor_hash)
);
CREATE INDEX ix_refresh_familia ON oauth.refresh_token(familia_id);
CREATE INDEX ix_refresh_expira ON oauth.refresh_token(expira_en) WHERE revocado = FALSE;

CREATE TABLE oauth.token_revocado (
    jti        TEXT PRIMARY KEY,
    usuario_id BIGINT NOT NULL REFERENCES central.usuario(usuario_id),
    motivo     TEXT,
    expira_en  TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ix_token_revocado_expira ON oauth.token_revocado(expira_en);

ALTER TABLE central.usuario_evento
    ADD CONSTRAINT usuario_evento_sesion_id_fkey FOREIGN KEY (sesion_id) REFERENCES oauth.sesion(sesion_id);


-- Código de autorización OAuth: vive pocos minutos, se canjea una sola vez, solo con la redirect_uri exacta y con el verificador PKCE
-- que corresponde al challenge con que se pidió. Nace de una sesión de inicio de sesión.
CREATE TABLE oauth.codigo_autorizacion (
    codigo_id    BIGSERIAL PRIMARY KEY,
    cliente_id   BIGINT NOT NULL REFERENCES oauth.credencial_cliente(cliente_id),
    usuario_id   BIGINT NOT NULL REFERENCES central.usuario(usuario_id),
    codigo_hash  TEXT   NOT NULL,   -- solo la huella: el código viaja una vez y no se guarda
    redirect_uri TEXT   NOT NULL CONSTRAINT ck_codigo_redirect_https CHECK (redirect_uri ~ '^https://[^[:space:]#*]+$'),
    scopes       TEXT[] NOT NULL DEFAULT '{}',
    code_challenge        TEXT NOT NULL CONSTRAINT ck_codigo_challenge CHECK (code_challenge ~ '^[A-Za-z0-9_-]{43}$'),   -- SHA-256 del verificador, en base64 para URL
    code_challenge_method TEXT NOT NULL DEFAULT 'S256' CONSTRAINT ck_codigo_metodo CHECK (code_challenge_method = 'S256'),
    sesion_id    UUID NOT NULL REFERENCES oauth.sesion(sesion_id),
    expira_en    TIMESTAMPTZ NOT NULL,
    usado_en     TIMESTAMPTZ,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT ck_codigo_vida CHECK (expira_en <= created_at + interval '10 minutes'),
    CONSTRAINT uq_codigo_hash UNIQUE (cliente_id, codigo_hash)
);
CREATE INDEX ix_codigo_expira ON oauth.codigo_autorizacion(expira_en) WHERE usado_en IS NULL;

-- PKCE (RFC 7636), método S256: el «challenge» es el SHA-256 del verificador en base64 sin relleno y apto para URL. El verificador debe
-- tener de 43 a 128 caracteres; si no los tiene, devuelve vacío. La aplicación manda el challenge al pedir el código y el verificador al canjearlo.
CREATE OR REPLACE FUNCTION oauth.pkce_s256(p_verifier text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN p_verifier ~ '^[A-Za-z0-9._~-]{43,128}$'
              THEN translate(rtrim(encode(digest(p_verifier, 'sha256'), 'base64'), '='), '+/', '-_') END
$$;

-- Canjear el código. Devuelve un resultado (ok, usado, vencido, pkce_invalido...) en vez de lanzar un error: así el
-- intento queda registrado. Una sola consulta: valida con CASE y solo gasta el código si todo está bien. Exige el verificador PKCE
-- (el que corresponde al challenge con que se pidió el código) y que la sesión de inicio de sesión siga abierta. Devuelve también la sesión,
-- para que los refresh tokens que nazcan de este código queden ligados a ella.
CREATE OR REPLACE FUNCTION oauth.codigo_canjear(p_cliente_id bigint, p_codigo_hash text, p_redirect_uri text, p_code_verifier text)
RETURNS TABLE (resultado text, usuario bigint, organizacion bigint, scopes_otorgados text[], sesion uuid)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
WITH c AS (
    SELECT cd.codigo_id, cd.usuario_id, cd.scopes, cd.sesion_id, u.org_id,
           CASE WHEN cd.usado_en IS NOT NULL                            THEN 'usado'
                WHEN cd.expira_en < now()                               THEN 'vencido'
                WHEN cd.redirect_uri <> p_redirect_uri                  THEN 'redirect_distinta'   -- exacta, sin normalizar
                WHEN cl.estado <> 'activo'                              THEN 'cliente_inactivo'
                WHEN NOT p_redirect_uri = ANY (cl.redirect_uris)        THEN 'redirect_no_registrada'
                WHEN cd.code_challenge IS DISTINCT FROM oauth.pkce_s256(p_code_verifier) THEN 'pkce_invalido'
                WHEN s.revocada_en IS NOT NULL OR s.expira_en < now()   THEN 'sesion_inactiva'
                WHEN u.estado <> 'activo' OR u.deleted_at IS NOT NULL   THEN 'usuario_inactivo'
                WHEN o.estado <> 'activa' OR o.deleted_at IS NOT NULL   THEN 'organizacion_inactiva'
                ELSE 'ok' END AS res
    FROM oauth.codigo_autorizacion cd
    JOIN oauth.credencial_cliente cl ON cl.cliente_id = cd.cliente_id
    JOIN oauth.sesion s              ON s.sesion_id   = cd.sesion_id
    JOIN central.usuario u           ON u.usuario_id  = cd.usuario_id
    JOIN central.organizacion o      ON o.org_id = u.org_id
    WHERE cd.cliente_id = p_cliente_id AND cd.codigo_hash = p_codigo_hash
    FOR UPDATE OF cd
), gastado AS (
    UPDATE oauth.codigo_autorizacion SET usado_en = now()
    WHERE codigo_id IN (SELECT codigo_id FROM c WHERE res = 'ok') RETURNING 1
)
SELECT coalesce(c.res, 'invalido'),
       CASE WHEN c.res = 'ok' THEN c.usuario_id END,
       CASE WHEN c.res = 'ok' THEN c.org_id END,
       CASE WHEN c.res = 'ok' THEN c.scopes END,
       CASE WHEN c.res = 'ok' THEN c.sesion_id END
FROM (SELECT 1) AS uno LEFT JOIN c ON TRUE
$$;

-- Rotar el refresh token: entrega uno nuevo de la misma familia y deja el anterior «usado».
-- Si alguien presenta uno que ya se usó, se asume robo y se revoca la familia entera.
-- Si el refresh nació de una sesión de inicio de sesión (SSO) y esa sesión se cerró o venció, no rota. El nuevo hereda la sesión.
-- Una sola consulta con CASE: no hay ramas ni bucles y todo ocurre en una operación.
CREATE OR REPLACE FUNCTION oauth.rotar_refresh(p_cliente_id bigint, p_valor_hash text, p_nuevo_hash text, p_expira_en timestamptz)
RETURNS TABLE (resultado text, token_nuevo bigint, usuario bigint, organizacion bigint)
LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
WITH r AS (
    SELECT rt.token_id, rt.cliente_id, rt.usuario_id, rt.scopes, rt.familia_id, rt.sesion_id, u.org_id,
           CASE WHEN rt.revocado                                        THEN 'revocado'
                WHEN rt.usado_en IS NOT NULL                            THEN 'reutilizado'   -- ya se usó: alguien lo repite
                WHEN rt.expira_en < now()                               THEN 'vencido'
                WHEN cl.estado <> 'activo'                              THEN 'cliente_inactivo'
                WHEN s.sesion_id IS NOT NULL AND (s.revocada_en IS NOT NULL OR s.expira_en < now()) THEN 'sesion_inactiva'
                WHEN u.estado <> 'activo' OR u.deleted_at IS NOT NULL   THEN 'usuario_inactivo'
                WHEN o.estado <> 'activa' OR o.deleted_at IS NOT NULL   THEN 'organizacion_inactiva'
                ELSE 'ok' END AS res
    FROM oauth.refresh_token rt
    JOIN central.usuario u           ON u.usuario_id = rt.usuario_id
    JOIN central.organizacion o      ON o.org_id = u.org_id
    JOIN oauth.credencial_cliente cl ON cl.cliente_id = rt.cliente_id
    LEFT JOIN oauth.sesion s         ON s.sesion_id = rt.sesion_id
    WHERE rt.cliente_id = p_cliente_id AND rt.valor_hash = p_valor_hash
    FOR UPDATE OF rt
), robo AS (
    UPDATE oauth.refresh_token SET revocado = TRUE, revocado_en = now()
    WHERE familia_id IN (SELECT familia_id FROM r WHERE res = 'reutilizado') AND NOT revocado RETURNING 1
), nuevo AS (
    INSERT INTO oauth.refresh_token (cliente_id, usuario_id, valor_hash, scopes, expira_en, familia_id, sesion_id)
    SELECT cliente_id, usuario_id, p_nuevo_hash, scopes, p_expira_en, familia_id, sesion_id FROM r WHERE res = 'ok' RETURNING token_id
), viejo AS (
    UPDATE oauth.refresh_token SET usado_en = now(), reemplazado_por = (SELECT token_id FROM nuevo)
    WHERE token_id IN (SELECT token_id FROM r WHERE res = 'ok') RETURNING 1
), toque AS (
    UPDATE oauth.sesion SET ultimo_uso_en = now() WHERE sesion_id IN (SELECT sesion_id FROM r WHERE res = 'ok') RETURNING 1
)
SELECT coalesce(r.res, 'invalido'),
       (SELECT token_id FROM nuevo),
       CASE WHEN r.res IN ('ok', 'reutilizado') THEN r.usuario_id END,
       CASE WHEN r.res = 'ok' THEN r.org_id END
FROM (SELECT 1) AS uno LEFT JOIN r ON TRUE
$$;

-- Baja lógica: personas, usuarios, organizaciones y aplicaciones se dan de baja cambiando su estado. La API no puede
-- borrarlas (rls_central.sql le quita DELETE); un borrado directo de un administrador queda en la auditoría con la fila
-- completa, y si tiene dependientes las claves foráneas lo impiden.

-- Revocar una credencial cierra sus sesiones en la misma operación: todos sus refresh tokens quedan revocados.
CREATE OR REPLACE FUNCTION oauth.trg_cliente_revocado()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    UPDATE oauth.refresh_token SET revocado = TRUE, revocado_en = now() WHERE cliente_id = NEW.cliente_id AND NOT revocado;
    RETURN NULL;
END;
$$;
CREATE TRIGGER cliente_revocado AFTER UPDATE OF estado ON oauth.credencial_cliente
    FOR EACH ROW WHEN (NEW.estado = 'revocado' AND OLD.estado <> 'revocado') EXECUTE FUNCTION oauth.trg_cliente_revocado();

-- Dar de baja una aplicación corta todos sus accesos en la misma operación: las credenciales de todos sus entornos
-- quedan revocadas (y con ellas sus refresh tokens). La baja es definitiva: una aplicación dada de baja no se reactiva.
CREATE OR REPLACE FUNCTION central.trg_aplicacion_baja()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    UPDATE oauth.credencial_cliente SET estado = 'revocado' WHERE app_id = NEW.app_id AND estado <> 'revocado';
    RETURN NULL;
END;
$$;
CREATE TRIGGER aplicacion_baja AFTER UPDATE OF estado ON central.aplicacion
    FOR EACH ROW WHEN (NEW.estado = 'baja' AND OLD.estado <> 'baja') EXECUTE FUNCTION central.trg_aplicacion_baja();

CREATE OR REPLACE FUNCTION central.trg_aplicacion_definitiva()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'Una aplicación dada de baja no se reactiva: se registra una nueva';
END;
$$;
CREATE TRIGGER aplicacion_definitiva BEFORE UPDATE OF estado ON central.aplicacion
    FOR EACH ROW WHEN (OLD.estado = 'baja' AND NEW.estado <> 'baja') EXECUTE FUNCTION central.trg_aplicacion_definitiva();

-- Baja de un empleado: si el usuario deja de estar activo o se da de baja, sus sesiones se cierran en la
-- misma operación (refresh tokens revocados, dispositivos desactivados) y los tokens de acceso ya emitidos
-- dejan de valer porque las aplicaciones comparan su fecha con tokens_validos_desde.
-- La condición va en el WHEN del trigger: la función solo corre cuando de verdad hay una baja.
CREATE OR REPLACE FUNCTION central.trg_usuario_baja()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    NEW.tokens_validos_desde := now();
    UPDATE oauth.refresh_token SET revocado = TRUE, revocado_en = now() WHERE usuario_id = NEW.usuario_id AND NOT revocado;
    UPDATE central.dispositivo SET activo = FALSE, revocado_en = now() WHERE usuario_id = NEW.usuario_id AND revocado_en IS NULL;
    RETURN NEW;
END;
$$;
CREATE TRIGGER usuario_baja BEFORE UPDATE OF estado, deleted_at ON central.usuario
    FOR EACH ROW WHEN ((NEW.estado <> 'activo' AND OLD.estado = 'activo') OR (NEW.deleted_at IS NOT NULL AND OLD.deleted_at IS NULL))
    EXECUTE FUNCTION central.trg_usuario_baja();

-- Si la persona se da de baja (sale de la empresa), todas sus cuentas dejan de estar activas el mismo día
-- (cada una cierra sus sesiones por trg_usuario_baja) y su contraseña deja de valer.
CREATE OR REPLACE FUNCTION central.trg_persona_baja()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
BEGIN
    UPDATE central.usuario    SET estado = 'inactivo' WHERE persona_id = NEW.persona_id AND estado = 'activo';
    UPDATE central.credencial SET activo = FALSE      WHERE persona_id = NEW.persona_id AND activo;
    RETURN NEW;
END;
$$;
CREATE TRIGGER persona_baja AFTER UPDATE OF deleted_at ON central.persona
    FOR EACH ROW WHEN (NEW.deleted_at IS NOT NULL AND OLD.deleted_at IS NULL) EXECUTE FUNCTION central.trg_persona_baja();

-- Dar de alta a alguien en una organización: busca a la persona por documento y, si no existe, la crea.
-- Devuelve su persona_id; devuelve NULL si el documento ya está registrado con OTRO correo (así una organización
-- no puede enlazar a una persona que no conoce ni enterarse de sus datos).
CREATE OR REPLACE FUNCTION central.persona_asegurar(p_tipo_documento text, p_documento text, p_nombres text, p_email citext)
RETURNS bigint LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
WITH existe AS (
    SELECT persona_id, email FROM central.persona
    WHERE tipo_documento = p_tipo_documento AND documento = p_documento AND deleted_at IS NULL
), nueva AS (
    INSERT INTO central.persona (tipo_documento, documento, nombres, email)
    SELECT p_tipo_documento, p_documento, p_nombres, p_email WHERE NOT EXISTS (SELECT 1 FROM existe)
    RETURNING persona_id
), r AS (
    SELECT CASE WHEN EXISTS (SELECT 1 FROM existe WHERE email = p_email) THEN (SELECT persona_id FROM existe)
                WHEN EXISTS (SELECT 1 FROM existe)                       THEN NULL
                ELSE (SELECT persona_id FROM nueva) END AS id
)
-- anota la persona en la transacción: es la única que trg_usuario_persona deja enlazar a una organización
SELECT CASE WHEN id IS NULL THEN NULL ELSE set_config('app.persona_asegurada', id::text, true)::bigint END FROM r
$$;

CREATE OR REPLACE FUNCTION central.trg_usuario_persona()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND NEW.persona_id = OLD.persona_id THEN RETURN NEW; END IF;
    IF app.org_actual() IS NULL OR app.es_plataforma() THEN RETURN NEW; END IF;
    IF NEW.persona_id::text IS DISTINCT FROM current_setting('app.persona_asegurada', true) THEN
        RAISE EXCEPTION 'La persona de una cuenta se obtiene con central.persona_asegurar, en la misma transacción';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER persona_asegurada BEFORE INSERT OR UPDATE OF persona_id ON central.usuario
    FOR EACH ROW EXECUTE FUNCTION central.trg_usuario_persona();


-- Migración desde los sistemas anteriores: qué cuenta del sistema legado corresponde a qué persona de CENTRAL.
-- 'duplicado' apunta a la persona que se conservó; 'huerfano' es una cuenta sin persona (no se migra); 'pendiente' aún no se decide.
CREATE TABLE central.mapeo_usuario_legado (
    mapeo_id   BIGSERIAL PRIMARY KEY,
    sistema    TEXT NOT NULL,     -- de dónde viene: 'erp_anterior', 'gps_anterior'...
    legado_id  TEXT NOT NULL,     -- el id de la cuenta en ese sistema
    persona_id BIGINT REFERENCES central.persona(persona_id),
    estado     TEXT NOT NULL DEFAULT 'pendiente' CONSTRAINT ck_mapeo_estado CHECK (estado IN ('pendiente','migrado','duplicado','huerfano')),
    documento  TEXT,              -- con qué se unificó (cédula o correo)
    notas      TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_mapeo_legado UNIQUE (sistema, legado_id),
    CONSTRAINT ck_mapeo_persona CHECK ((estado IN ('migrado','duplicado')) = (persona_id IS NOT NULL))
);
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.mapeo_usuario_legado
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Separación de funciones: quien administra accesos no se aprueba los suyos. Nadie cambia sus propios roles
-- ni los permisos de un rol que él mismo tiene. app.usuario_actual() es NULL fuera de una petición (seeds, migraciones).
CREATE OR REPLACE FUNCTION central.trg_sin_autoasignacion()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'Separación de funciones: no puedes cambiar tus propios roles ni los permisos de un rol que tienes';
END;
$$;
CREATE TRIGGER sin_autoasignacion_alta BEFORE INSERT ON central.usuario_rol
    FOR EACH ROW WHEN (NEW.usuario_id = app.usuario_actual()) EXECUTE FUNCTION central.trg_sin_autoasignacion();
CREATE TRIGGER sin_autoasignacion_baja BEFORE UPDATE OF vigente_hasta ON central.usuario_rol
    FOR EACH ROW WHEN (OLD.usuario_id = app.usuario_actual() AND NEW.vigente_hasta IS DISTINCT FROM OLD.vigente_hasta)
    EXECUTE FUNCTION central.trg_sin_autoasignacion();

CREATE OR REPLACE FUNCTION central.trg_sin_autopermiso()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM central.usuario_rol WHERE usuario_id = app.usuario_actual() AND rol_id = NEW.rol_id AND vigente_hasta IS NULL) THEN
        RAISE EXCEPTION 'Separación de funciones: no puedes cambiar los permisos de un rol que tú tienes';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER sin_autopermiso BEFORE INSERT OR UPDATE OF vigente_hasta ON central.rol_permiso
    FOR EACH ROW EXECUTE FUNCTION central.trg_sin_autopermiso();

CREATE OR REPLACE FUNCTION central.trg_asignacion_alta()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    -- en una petición de la API, quién otorga y desde cuándo no lo decide quien escribe (seeds y migraciones conservan sus valores)
    IF app.org_actual() IS NOT NULL THEN
        NEW.otorgado_por := app.usuario_actual();
        NEW.vigente_desde := now();
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER asignacion_alta BEFORE INSERT ON central.usuario_rol FOR EACH ROW EXECUTE FUNCTION central.trg_asignacion_alta();
CREATE TRIGGER asignacion_alta BEFORE INSERT ON central.rol_permiso FOR EACH ROW EXECUTE FUNCTION central.trg_asignacion_alta();

ALTER TABLE central.credencial ADD CONSTRAINT ck_credencial_hash
    CHECK (hash_password ~ '^\$(2[aby]\$[0-9]{2}\$|argon2(id|i|d)\$)') NOT VALID;   -- solo huellas bcrypt o argon2 (las filas de antes no se revisan)
ALTER TABLE central.persona ADD CONSTRAINT ck_persona_email
    CHECK (email ~ '^[^@[:space:]]+@[^@[:space:]]+$') NOT VALID;

-- Auditoría de lo que se asigna y se revoca: catálogo de permisos, dispositivos, aplicaciones y tokens revocados.
-- Del refresh token solo se audita el momento en que se revoca (no cada inicio de sesión).
DO $$
DECLARE t record;
BEGIN
    FOR t IN SELECT * FROM (VALUES
        ('central','modulo','modulo_id'), ('central','accion','accion_id'), ('central','permiso','permiso_id'),
        ('central','dispositivo','dispositivo_id'),
        ('oauth','credencial_cliente','cliente_id'), ('oauth','token_revocado','jti'),
        ('central','mapeo_usuario_legado','mapeo_id'), ('central','aplicacion','app_id'),
        ('central','cat_tipo_aplicacion','codigo'), ('central','cat_criticidad','codigo'),
        ('central','cat_estado_aplicacion','codigo'), ('central','cat_entorno','codigo'), ('central','cat_estado_version','codigo'),
        ('central','aplicacion_version','version_id'), ('central','catalogo_version','catalogo_version_id'), ('central','cat_tipo_evento','codigo'), ('central','cat_tipo_token_accion','codigo'), ('central','factor_mfa','factor_id'), ('oauth','clave_firma','clave_id')
    ) AS v(esquema, tabla, pk)
    LOOP
        EXECUTE format('CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON %I.%I FOR EACH ROW EXECUTE FUNCTION central.trg_auditar(%L)',
                       t.esquema, t.tabla, t.pk);
    END LOOP;
END $$;
CREATE TRIGGER auditar_revocacion AFTER UPDATE OF revocado ON oauth.refresh_token
    FOR EACH ROW WHEN (NEW.revocado AND NOT OLD.revocado)
    EXECUTE FUNCTION central.trg_auditar('token_id');

-- =====================================================================
-- Qué puede hacer cada usuario: usuario -> roles activos -> permisos.
-- Solo cuentan usuarios activos de organizaciones activas, asignaciones vigentes, roles activos, permisos vigentes y módulos (y el módulo de un submódulo) y acciones activos.
-- app_id es la aplicación dueña del permiso: al emitir un token para una credencial de esa aplicación
-- (oauth.credencial_cliente.app_id) solo se incluyen los permisos de su propio catálogo.
-- security_invoker: cada quien ve lo que su RLS le deja ver.
-- =====================================================================
CREATE VIEW central.v_permiso_usuario WITH (security_invoker = true) AS
SELECT DISTINCT u.usuario_id, u.org_id, m.app_id, m.codigo AS modulo, a.codigo AS accion, p.codigo AS permiso
FROM central.usuario u
JOIN central.usuario_rol ur ON ur.usuario_id = u.usuario_id AND ur.vigente_desde <= now() AND coalesce(ur.vigente_hasta, 'infinity') > now()
JOIN central.rol r          ON r.rol_id = ur.rol_id AND r.activo
JOIN central.rol_permiso rp ON rp.rol_id = r.rol_id AND rp.vigente_desde <= now() AND coalesce(rp.vigente_hasta, 'infinity') > now()
JOIN central.permiso p      ON p.permiso_id = rp.permiso_id
JOIN central.accion a       ON a.accion_id = p.accion_id AND a.activo
JOIN central.modulo m       ON m.modulo_id = p.modulo_id AND m.activo
LEFT JOIN central.modulo mp ON mp.modulo_id = m.modulo_padre_id
JOIN central.organizacion o ON o.org_id = u.org_id AND o.estado = 'activa' AND o.deleted_at IS NULL
WHERE u.deleted_at IS NULL AND u.estado = 'activo' AND coalesce(mp.activo, TRUE)
  AND p.vigente_desde <= now() AND coalesce(p.vigente_hasta, 'infinity') > now();

-- Historial de accesos: cada permiso que un usuario tuvo, por qué rol, desde cuándo, hasta cuándo y quién lo otorgó.
-- La ventana es la parte común de la asignación del rol al usuario y de la del permiso al rol (LEAST ignora el vacío).
-- «¿Qué permisos tenía el 5 de marzo?»:
--   SELECT DISTINCT permiso FROM central.v_permiso_historial
--   WHERE usuario_id = 42 AND vigente_desde <= '2026-03-05' AND (vigente_hasta IS NULL OR vigente_hasta > '2026-03-05');
-- Es el historial de las asignaciones; no reconstruye si el usuario, el rol o el módulo estaban activos ese día.
CREATE VIEW central.v_permiso_historial WITH (security_invoker = true) AS
SELECT ur.usuario_id, m.app_id, p.codigo AS permiso, r.nombre AS rol,
       GREATEST(ur.vigente_desde, rp.vigente_desde) AS vigente_desde,
       LEAST(ur.vigente_hasta, rp.vigente_hasta)    AS vigente_hasta,
       ur.otorgado_por AS rol_otorgado_por, rp.otorgado_por AS permiso_otorgado_por
FROM central.usuario_rol ur
JOIN central.rol r          ON r.rol_id = ur.rol_id
JOIN central.rol_permiso rp ON rp.rol_id = r.rol_id
JOIN central.permiso p      ON p.permiso_id = rp.permiso_id
JOIN central.modulo m       ON m.modulo_id = p.modulo_id
WHERE GREATEST(ur.vigente_desde, rp.vigente_desde) < coalesce(LEAST(ur.vigente_hasta, rp.vigente_hasta), 'infinity');

-- Qué permisos tenía cada versión del catálogo de una aplicación: los que estaban vigentes el día que se publicó.
-- Qué cambió entre la versión 1 y la 2 de la aplicación 7:
--   SELECT 'nuevo' AS cambio, permiso FROM central.v_catalogo_permiso WHERE app_id = 7 AND numero = 2
--     AND permiso NOT IN (SELECT permiso FROM central.v_catalogo_permiso WHERE app_id = 7 AND numero = 1)
--   UNION ALL
--   SELECT 'retirado', permiso FROM central.v_catalogo_permiso WHERE app_id = 7 AND numero = 1
--     AND permiso NOT IN (SELECT permiso FROM central.v_catalogo_permiso WHERE app_id = 7 AND numero = 2);
CREATE VIEW central.v_catalogo_permiso WITH (security_invoker = true) AS
SELECT cv.app_id, cv.numero, cv.publicada_en, p.codigo AS permiso, p.descripcion
FROM central.catalogo_version cv
JOIN central.modulo m  ON m.app_id = cv.app_id
JOIN central.permiso p ON p.modulo_id = m.modulo_id
                      AND p.vigente_desde <= cv.publicada_en AND coalesce(p.vigente_hasta, 'infinity') > cv.publicada_en;

-- Árbol de módulos: cada módulo con sus submódulos y cuántos permisos tiene cada nivel fino.
-- Un módulo con submódulos no tiene permisos propios; uno sin submódulos los tiene directamente.
CREATE VIEW central.v_modulo_arbol WITH (security_invoker = true) AS
SELECT m.app_id, coalesce(p.codigo, m.codigo) AS modulo, CASE WHEN p.modulo_id IS NOT NULL THEN m.codigo END AS submodulo,
       m.nombre, m.activo,
       (SELECT count(*) FROM central.permiso x WHERE x.modulo_id = m.modulo_id) AS permisos
FROM central.modulo m
LEFT JOIN central.modulo p ON p.modulo_id = m.modulo_padre_id
ORDER BY m.app_id, coalesce(p.codigo, m.codigo), m.codigo;

-- Catálogo de aplicaciones de un vistazo: tipo, criticidad, responsable, entornos con credencial activa y módulos.
-- Las de criticidad alta se revisan primero (cat_criticidad.orden).
CREATE VIEW central.v_catalogo_aplicaciones WITH (security_invoker = true) AS
SELECT a.app_id, a.codigo, a.nombre, a.tipo, a.criticidad, a.estado, a.area_responsable, a.contacto_tecnico,
       (SELECT array_agg(c.entorno ORDER BY e.orden) FROM oauth.credencial_cliente c
         JOIN central.cat_entorno e ON e.codigo = c.entorno WHERE c.app_id = a.app_id AND c.estado = 'activo') AS entornos_activos,
       (SELECT count(*) FROM central.modulo m WHERE m.app_id = a.app_id AND m.activo) AS modulos
FROM central.aplicacion a
JOIN central.cat_criticidad k ON k.codigo = a.criticidad
ORDER BY k.orden, a.codigo;

-- Revisión periódica de accesos (cada 3 o 6 meses): quién tiene qué roles y cuándo entró por última vez.
-- Quien lleva mucho sin ingresar es candidato a retirársele el acceso. Supone que la API anota tipo = 'login' en usuario_evento.
CREATE VIEW central.v_revision_accesos WITH (security_invoker = true) AS
SELECT u.usuario_id, u.org_id, p.email, p.nombres, u.estado,
       (SELECT array_agg(r.nombre ORDER BY r.nombre) FROM central.usuario_rol ur JOIN central.rol r ON r.rol_id = ur.rol_id
         WHERE ur.usuario_id = u.usuario_id AND ur.vigente_desde <= now() AND coalesce(ur.vigente_hasta, 'infinity') > now()) AS roles,
       l.ultimo_ingreso,
       CURRENT_DATE - l.ultimo_ingreso::date AS dias_sin_ingresar,
       app.mfa_activa(u.persona_id) AS mfa_activo
FROM central.usuario u
JOIN central.persona p ON p.persona_id = u.persona_id
LEFT JOIN LATERAL (SELECT max(e.creado_en) AS ultimo_ingreso FROM central.usuario_evento e
                    WHERE e.usuario_id = u.usuario_id AND e.tipo = 'login') l ON TRUE
WHERE u.deleted_at IS NULL;

-- =====================================================================
-- Índices de claves foráneas
-- =====================================================================
DO $$
DECLARE k record;
BEGIN
    FOR k IN
        SELECT c.conrelid::regclass AS tabla, a.attname AS columna, cl.relname
        FROM pg_constraint c JOIN pg_class cl ON cl.oid = c.conrelid
        JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
        WHERE c.contype = 'f' AND array_length(c.conkey, 1) = 1
          AND NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indrelid = c.conrelid AND i.indkey[0] = c.conkey[1])
    LOOP
        EXECUTE format('CREATE INDEX %I ON %s (%I)', 'ix_' || k.relname || '_' || k.columna, k.tabla, k.columna);
    END LOOP;
END $$;

-- =====================================================================
-- Notas
-- 1. RLS: rls_central.sql. El login lo hacen las funciones app.login_buscar,
--    app.refresh_buscar y app.cliente_oauth_buscar definidas allí.
-- 2. Cada sistema replica organizacion y usuario en su propio esquema registry.
--    Al crear o modificar aquí, el backend actualiza las réplicas en la misma operación.
-- =====================================================================

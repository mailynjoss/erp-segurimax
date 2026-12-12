-- ============================================================
-- 002_central.sql
-- Schema CENTRAL: organizaciones (tenants), identidad de usuarios,
-- credenciales, bitácora, catálogo RBAC dinámico.
-- Patrón basado en ku_central v01.
-- ============================================================

-- ── Organizaciones ────────────────────────────────────────────
-- Cada cooperativa, banco o agencia externa es un tenant.
-- SERLOGIN mismo tiene tipo = 'plataforma'.

CREATE TABLE central.organizacion (
    org_id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    slug            TEXT NOT NULL UNIQUE
                        CHECK (slug ~ '^[a-z][a-z0-9-]+$'),
    nombre          TEXT NOT NULL,
    ruc             TEXT,
    tipo            TEXT NOT NULL DEFAULT 'cooperativa'
                        CHECK (tipo IN ('plataforma', 'cooperativa', 'banco', 'empresa')),
    contacto        TEXT,
    telefono        TEXT,
    direccion       TEXT,
    estado          TEXT NOT NULL DEFAULT 'activo'
                        CHECK (estado IN ('activo', 'suspendido', 'cancelado')),
    creado_en       TIMESTAMPTZ NOT NULL DEFAULT now(),
    actualizado_en  TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE central.organizacion IS
    'Tenant del sistema. Una fila por cooperativa, banco u organización cliente. SERLOGIN tiene tipo=plataforma con org_id=1.';
COMMENT ON COLUMN central.organizacion.slug IS
    'Identificador URL-safe, ej. "coac-calceta". Solo para mostrar; las FK usan org_id.';
COMMENT ON COLUMN central.organizacion.tipo IS
    'plataforma = SERLOGIN S.A.S. (único). cooperativa | banco | empresa = clientes del servicio.';
COMMENT ON COLUMN central.organizacion.estado IS
    'Compuerta operativa: activo | suspendido | cancelado. No se borra la fila: se cancela.';

CREATE TRIGGER trg_organizacion_actualizado
    BEFORE UPDATE ON central.organizacion
    FOR EACH ROW EXECUTE FUNCTION central.f_actualizar_timestamp();

-- ── Usuarios ──────────────────────────────────────────────────

CREATE TABLE central.usuario (
    usuario_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    org_id          BIGINT NOT NULL
                        REFERENCES central.organizacion(org_id) ON DELETE RESTRICT,
    tipo_documento  TEXT NOT NULL DEFAULT 'cedula'
                        CHECK (tipo_documento IN ('cedula', 'ruc', 'pasaporte')),
    documento       TEXT NOT NULL,
    nombres         TEXT NOT NULL,
    apellidos       TEXT NOT NULL,
    email           TEXT NOT NULL UNIQUE
                        CHECK (email ~ '^[^@\s]+@[^@\s]+\.[a-z]{2,}$'),
    telefono        TEXT,
    estado          TEXT NOT NULL DEFAULT 'activo'
                        CHECK (estado IN ('pendiente', 'activo', 'suspendido', 'dado_de_baja')),
    creado_en       TIMESTAMPTZ NOT NULL DEFAULT now(),
    actualizado_en  TIMESTAMPTZ NOT NULL DEFAULT now(),
    baja_en         TIMESTAMPTZ,
    baja_motivo     TEXT,

    CONSTRAINT uq_usuario_documento UNIQUE (tipo_documento, documento),
    CONSTRAINT chk_baja_coherente CHECK (
        (estado = 'dado_de_baja') = (baja_en IS NOT NULL AND baja_motivo IS NOT NULL))
);

COMMENT ON TABLE central.usuario IS
    'Identidad de cada persona del sistema. El claim "sub" del JWT es usuario_id. org_id indica a qué organización pertenece.';
COMMENT ON COLUMN central.usuario.estado IS
    'pendiente = creado sin activar. activo = operativo. suspendido = inhabilitado temporalmente. dado_de_baja = salida definitiva (exige baja_en + baja_motivo).';

CREATE INDEX ix_usuario_org ON central.usuario (org_id);

CREATE TRIGGER trg_usuario_actualizado
    BEFORE UPDATE ON central.usuario
    FOR EACH ROW EXECUTE FUNCTION central.f_actualizar_timestamp();

-- ── Credenciales ──────────────────────────────────────────────

CREATE TABLE central.credencial (
    credencial_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    usuario_id      BIGINT NOT NULL UNIQUE
                        REFERENCES central.usuario(usuario_id) ON DELETE RESTRICT,
    password_hash   TEXT NOT NULL,
    debe_cambiar    BOOLEAN NOT NULL DEFAULT true,
    bloqueada       BOOLEAN NOT NULL DEFAULT false,
    ultimo_acceso   TIMESTAMPTZ,
    expira_en       TIMESTAMPTZ,
    creado_en       TIMESTAMPTZ NOT NULL DEFAULT now(),
    rotado_en       TIMESTAMPTZ
);

COMMENT ON TABLE central.credencial IS
    'Cuenta de acceso de un usuario: password (hash bcrypt/argon2) + estado. Una sola por usuario (UNIQUE). El login usa central.usuario.email como identificador.';
COMMENT ON COLUMN central.credencial.password_hash IS
    'Hash del password (bcrypt). Nunca texto plano.';
COMMENT ON COLUMN central.credencial.bloqueada IS
    'true = bloqueo de seguridad (N fallos seguidos). Reversible. Distinto de usuario.estado=suspendido.';

-- ── Bitácora de eventos (append-only) ────────────────────────

CREATE TABLE central.usuario_evento (
    evento_id           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    ocurrido_en         TIMESTAMPTZ NOT NULL DEFAULT now(),
    tipo                TEXT NOT NULL
                            CHECK (tipo IN (
                                'ingreso', 'salida', 'fallo-credencial',
                                'bloqueo', 'desbloqueo', 'cambio-credencial',
                                'rol-otorgado', 'rol-revocado')),
    usuario_id          BIGINT,
    actor_id            BIGINT,
    credencial_id       BIGINT,
    identificador_usado TEXT,
    ip                  INET,
    exito               BOOLEAN NOT NULL,
    detalle             JSONB
);

COMMENT ON TABLE central.usuario_evento IS
    'Bitácora de seguridad. Append-only: los triggers bloquean UPDATE y DELETE. Sin FK en usuario_id/actor_id/credencial_id para que el log sobreviva a cualquier cambio.';

CREATE INDEX ix_evento_usuario  ON central.usuario_evento (usuario_id, ocurrido_en DESC)
    WHERE usuario_id IS NOT NULL;
CREATE INDEX ix_evento_fallos   ON central.usuario_evento (usuario_id, ocurrido_en DESC)
    WHERE NOT exito;

CREATE OR REPLACE FUNCTION central.f_evento_inmutable()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'central.usuario_evento es append-only: % no permitido', TG_OP;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_evento_inmutable
    BEFORE UPDATE OR DELETE ON central.usuario_evento
    FOR EACH ROW EXECUTE FUNCTION central.f_evento_inmutable();

-- ── Catálogo RBAC ─────────────────────────────────────────────
-- modulo → accion → permiso (código auto-generado por trigger)
-- rol (por org) → rol_permiso → usuario_rol

CREATE TABLE central.modulo (
    modulo_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    parent_id   BIGINT REFERENCES central.modulo(modulo_id) ON DELETE RESTRICT,
    codigo      TEXT NOT NULL UNIQUE,
    nombre      TEXT NOT NULL,
    descripcion TEXT,
    orden       SMALLINT NOT NULL DEFAULT 0,
    estado      TEXT NOT NULL DEFAULT 'activo'
                    CHECK (estado IN ('activo', 'inactivo')),
    creado_en   TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE central.modulo IS
    'Catálogo de módulos del ERP (inventario, flota, central, etc.). Jerarquía libre por parent_id. Los permisos apuntan aquí.';

CREATE TABLE central.accion (
    accion_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    codigo      TEXT NOT NULL UNIQUE,
    descripcion TEXT NOT NULL
);

COMMENT ON TABLE central.accion IS
    'Catálogo de acciones posibles sobre un módulo: leer, crear, actualizar, eliminar, exportar, aprobar.';

CREATE TABLE central.permiso (
    permiso_id  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    modulo_id   BIGINT NOT NULL REFERENCES central.modulo(modulo_id) ON DELETE RESTRICT,
    accion_id   BIGINT NOT NULL REFERENCES central.accion(accion_id) ON DELETE RESTRICT,
    codigo      TEXT NOT NULL UNIQUE,
    descripcion TEXT,
    estado      TEXT NOT NULL DEFAULT 'activo'
                    CHECK (estado IN ('activo', 'inactivo')),
    creado_en   TIMESTAMPTZ NOT NULL DEFAULT now(),

    UNIQUE (modulo_id, accion_id)
);

COMMENT ON TABLE central.permiso IS
    'Combinación módulo+acción. El código (ej. "inventario.compras.aprobar") lo genera el trigger automáticamente.';

CREATE OR REPLACE FUNCTION central.f_calcular_codigo_permiso()
RETURNS TRIGGER AS $$
BEGIN
    SELECT m.codigo || '.' || a.codigo INTO NEW.codigo
    FROM central.modulo m
    JOIN central.accion a ON a.accion_id = NEW.accion_id
    WHERE m.modulo_id = NEW.modulo_id;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_permiso_codigo
    BEFORE INSERT OR UPDATE OF modulo_id, accion_id ON central.permiso
    FOR EACH ROW EXECUTE FUNCTION central.f_calcular_codigo_permiso();

CREATE TABLE central.rol (
    rol_id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    org_id          BIGINT NOT NULL
                        REFERENCES central.organizacion(org_id) ON DELETE RESTRICT,
    codigo          TEXT NOT NULL,
    nombre          TEXT NOT NULL,
    descripcion     TEXT,
    estado          TEXT NOT NULL DEFAULT 'activo'
                        CHECK (estado IN ('activo', 'inactivo')),
    creado_en       TIMESTAMPTZ NOT NULL DEFAULT now(),
    actualizado_en  TIMESTAMPTZ NOT NULL DEFAULT now(),

    UNIQUE (org_id, codigo)
);

COMMENT ON TABLE central.rol IS
    'Rol definido por una organización. No es catálogo de plataforma: cada org arma los suyos. codigo único dentro de la org.';

CREATE TRIGGER trg_rol_actualizado
    BEFORE UPDATE ON central.rol
    FOR EACH ROW EXECUTE FUNCTION central.f_actualizar_timestamp();

CREATE TABLE central.rol_permiso (
    rol_id      BIGINT NOT NULL REFERENCES central.rol(rol_id) ON DELETE CASCADE,
    permiso_id  BIGINT NOT NULL REFERENCES central.permiso(permiso_id) ON DELETE CASCADE,
    permitir    BOOLEAN NOT NULL DEFAULT true,
    creado_en   TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (rol_id, permiso_id)
);

COMMENT ON TABLE central.rol_permiso IS
    'Asigna un permiso a un rol. permitir=true concede; permitir=false es veto explícito. El veto gana (lógica de la aplicación).';

CREATE TABLE central.usuario_rol (
    usuario_id      BIGINT NOT NULL REFERENCES central.usuario(usuario_id) ON DELETE CASCADE,
    rol_id          BIGINT NOT NULL REFERENCES central.rol(rol_id) ON DELETE CASCADE,
    activo          BOOLEAN NOT NULL DEFAULT true,
    asignado_en     TIMESTAMPTZ NOT NULL DEFAULT now(),
    actualizado_en  TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (usuario_id, rol_id)
);

COMMENT ON TABLE central.usuario_rol IS
    'Qué rol(es) tiene cada usuario. activo=false = revocado (se conserva para historial).';

CREATE TRIGGER trg_usuario_rol_actualizado
    BEFORE UPDATE ON central.usuario_rol
    FOR EACH ROW EXECUTE FUNCTION central.f_actualizar_timestamp();

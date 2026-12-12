-- ============================================================
-- 006_fixes.sql
-- Correcciones de integridad y escalabilidad detectadas en
-- revisión del modelo. Todos los cambios son seguros en una
-- base vacía o con datos de seed únicamente.
-- ============================================================

-- ── Fix 1: ENUM → TEXT + CHECK en flota.vehiculo.estado ──────
-- Un TYPE ENUM en PostgreSQL no tiene rollback en ALTER TYPE:
-- si se necesita añadir un valor, requiere bloqueo de tabla.
-- TEXT + CHECK es más flexible y consistente con el resto del schema.
--
-- IMPORTANTE: el constraint chk_exclusion_coherente compara
-- estado (ENUM) con literales TEXT. Hay que soltarlo antes del
-- ALTER COLUMN o PostgreSQL rechaza la conversión de tipos.

-- El constraint usa el ENUM en comparación: soltar primero
ALTER TABLE flota.vehiculo DROP CONSTRAINT chk_exclusion_coherente;

-- El DEFAULT 'ACTIVA' también referencia el ENUM: soltar antes del DROP TYPE
ALTER TABLE flota.vehiculo ALTER COLUMN estado DROP DEFAULT;

-- Ahora sí se puede cambiar el tipo de columna
ALTER TABLE flota.vehiculo
    ALTER COLUMN estado TYPE TEXT USING estado::TEXT;

-- Con el DEFAULT y el constraint soltados, el ENUM ya no tiene dependencias
DROP TYPE flota.estado_vehiculo;

-- Restaurar DEFAULT como TEXT
ALTER TABLE flota.vehiculo
    ALTER COLUMN estado SET DEFAULT 'ACTIVA';

-- Nuevo CHECK de valores válidos (TEXT ↔ TEXT, sin problema)
ALTER TABLE flota.vehiculo
    ADD CONSTRAINT chk_vehiculo_estado
    CHECK (estado IN ('ACTIVA', 'MANTENIMIENTO', 'NO_OPERATIVA', 'EXCLUIDA', 'BAJA'));

-- Restaurar constraint de coherencia (ahora TEXT ↔ TEXT)
ALTER TABLE flota.vehiculo
    ADD CONSTRAINT chk_exclusion_coherente CHECK (
        (estado IN ('EXCLUIDA', 'BAJA')) = (motivo_exclusion IS NOT NULL));

COMMENT ON COLUMN flota.vehiculo.estado IS
    'ACTIVA | MANTENIMIENTO | NO_OPERATIVA | EXCLUIDA | BAJA. TEXT+CHECK permite añadir valores sin bloqueo de tabla.';

-- ── Fix 2: UNIQUE en orden_trabajo.numero ─────────────────────
-- Sin UNIQUE el número de OT puede duplicarse si dos procesos
-- insertan al mismo tiempo usando el mismo valor de secuencia.

ALTER TABLE inventario.orden_trabajo
    ADD CONSTRAINT uq_ot_numero UNIQUE (numero);

-- ── Fix 3: CHECK >= 0 en kardex.valor ────────────────────────
-- Todos los montos del sistema tienen protección de no-negativos
-- excepto kardex.valor. Consistencia con el resto del schema.

ALTER TABLE inventario.kardex
    ADD CONSTRAINT chk_kardex_valor CHECK (valor >= 0);

-- ── Fix 4: Índice en central.modulo.parent_id ─────────────────
-- Queries de jerarquía (WITH RECURSIVE) y joins entre módulo
-- padre-hijo no tienen soporte de índice.

CREATE INDEX ix_modulo_parent ON central.modulo (parent_id)
    WHERE parent_id IS NOT NULL;

-- ── Fix 5: rol_permiso ON DELETE RESTRICT (era CASCADE) ───────
-- Si un rol se borra accidentalmente, CASCADE eliminaba todos
-- sus permisos sin traza. RESTRICT fuerza a desasignar primero.

ALTER TABLE central.rol_permiso
    DROP CONSTRAINT rol_permiso_rol_id_fkey;

ALTER TABLE central.rol_permiso
    ADD CONSTRAINT rol_permiso_rol_id_fkey
    FOREIGN KEY (rol_id) REFERENCES central.rol(rol_id) ON DELETE RESTRICT;

-- ── Fix 6: UNIQUE parcial en asignacion_moto vigente ─────────
-- El índice ix_asignacion_vigente era solo INDEX, no UNIQUE.
-- Sin UNIQUE la BD no garantiza que exista como máximo UNA
-- asignación vigente (fecha_fin IS NULL) por vehículo.
-- La aplicación y el trigger protegen, pero la BD debe hacerlo también.

DROP INDEX IF EXISTS flota.ix_asignacion_vigente;

CREATE UNIQUE INDEX uq_asignacion_vigente
    ON flota.asignacion_moto (vehiculo_id)
    WHERE fecha_fin IS NULL;

COMMENT ON INDEX flota.uq_asignacion_vigente IS
    'Garantiza que cada vehículo tenga a lo sumo una asignación activa (fecha_fin IS NULL).';

-- ── Fix 7: Índice compuesto en kardex (producto + fecha) ──────
-- La consulta más frecuente es "últimos N movimientos del
-- producto X" → necesita producto_id + fecha DESC.
-- El índice simple ix_kardex_producto fuerza un sort posterior.

DROP INDEX IF EXISTS inventario.ix_kardex_producto;

CREATE INDEX ix_kardex_producto_fecha
    ON inventario.kardex (producto_id, fecha DESC);

-- ── Fix 8: Índice en refresh_token expiración ─────────────────
-- El job de limpieza de tokens expirados hace full-scan sin índice.

CREATE INDEX ix_refresh_expira
    ON oauth.refresh_token (expira_en)
    WHERE NOT revocado;

-- ── Fix 9: Email case-insensitive en central.usuario ──────────
-- 'Admin@Serlogin.com' ≠ 'admin@serlogin.com' en TEXT UNIQUE.
-- Se reemplaza el UNIQUE exacto por índice funcional en lower(email).

ALTER TABLE central.usuario DROP CONSTRAINT IF EXISTS usuario_email_key;

CREATE UNIQUE INDEX uq_usuario_email_ci
    ON central.usuario (lower(email));

COMMENT ON COLUMN central.usuario.email IS
    'Login y contacto. Único sin distinción de mayúsculas (índice sobre lower(email)). Siempre almacenar en minúsculas desde la aplicación.';

-- ── Fix 10: Trigger anti-DELETE en central.usuario ───────────
-- Usuarios nunca se borran físicamente: se dan de baja con
-- estado = dado_de_baja. Un DELETE accidental rompería historial
-- de kardex, OT y asignaciones (FK ON DELETE SET NULL los desvincula).

CREATE OR REPLACE FUNCTION central.f_usuario_no_delete()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION
        'central.usuario no se borra físicamente. Use estado = ''dado_de_baja'' con baja_en y baja_motivo.';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_usuario_no_delete
    BEFORE DELETE ON central.usuario
    FOR EACH ROW EXECUTE FUNCTION central.f_usuario_no_delete();

-- ── Fix 11: Auto-revocar tokens al dar de baja a un usuario ───
-- Cuando usuario.estado pasa a 'dado_de_baja', sus refresh tokens
-- activos deben invalidarse automáticamente.

CREATE OR REPLACE FUNCTION central.f_revocar_tokens_baja()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.estado = 'dado_de_baja' AND OLD.estado <> 'dado_de_baja' THEN
        UPDATE oauth.refresh_token
        SET revocado    = true,
            revocado_en = now()
        WHERE usuario_id = NEW.usuario_id
          AND NOT revocado;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_baja_revocar_tokens
    AFTER UPDATE OF estado ON central.usuario
    FOR EACH ROW EXECUTE FUNCTION central.f_revocar_tokens_baja();

-- ── Fix 12: Índice en novedad para queries por vehículo ───────
-- Preparativo para la tabla novedad (006 la referencia, 007 la crea).
-- Nada que hacer aquí — los índices van en 007_flujos.sql.

-- ── Fix 13: Índice en kardex por fecha (global) ───────────────
-- Para el kardex global (todos los productos, rango de fechas).

CREATE INDEX ix_kardex_fecha_global
    ON inventario.kardex (fecha DESC);

-- ============================================================
-- 004_flota.sql
-- Schema FLOTA: vehículos, agencias (sub-entidad de org) y
-- asignaciones (append-only — historial completo de traslados).
-- ============================================================

-- ── Estado del vehículo ───────────────────────────────────────

CREATE TYPE flota.estado_vehiculo AS ENUM (
    'ACTIVA',
    'MANTENIMIENTO',
    'NO_OPERATIVA',
    'EXCLUIDA',
    'BAJA'
);

COMMENT ON TYPE flota.estado_vehiculo IS
    'ACTIVA=operativa normal. MANTENIMIENTO=en taller. NO_OPERATIVA=sin asignación activa por más de DIAS_SIN_ORDEN_NO_OP días. EXCLUIDA=retirada temporalmente por supervisión. BAJA=salida definitiva.';

-- ── Vehículos ─────────────────────────────────────────────────

CREATE TABLE flota.vehiculo (
    vehiculo_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    placa               TEXT NOT NULL UNIQUE,
    numero_unidad       TEXT,
    color_identificador TEXT,
    estado              flota.estado_vehiculo NOT NULL DEFAULT 'ACTIVA',
    marca               TEXT NOT NULL,
    modelo              TEXT NOT NULL,
    anio                SMALLINT,
    cilindraje          TEXT,
    numero_motor        TEXT,
    numero_chasis       TEXT,
    fecha_adquisicion   DATE,
    valor_adquisicion   NUMERIC(12,2),
    km_actuales         INT NOT NULL DEFAULT 0 CHECK (km_actuales >= 0),
    km_proximo_servicio INT,
    motivo_exclusion    TEXT,
    fecha_exclusion     DATE,
    activo              BOOLEAN NOT NULL DEFAULT true,
    creado_en           TIMESTAMPTZ NOT NULL DEFAULT now(),
    actualizado_en      TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT chk_exclusion_coherente CHECK (
        (estado IN ('EXCLUIDA', 'BAJA')) = (motivo_exclusion IS NOT NULL))
);

COMMENT ON TABLE flota.vehiculo IS
    'Unidad de la flota. km_proximo_servicio se recalcula al cerrar una OT. motivo_exclusion obligatorio cuando estado=EXCLUIDA|BAJA.';
COMMENT ON COLUMN flota.vehiculo.estado IS
    'Máquina de estados del Flujo A. Transiciones controladas por el servicio (no libre-para-todos).';

CREATE INDEX ix_vehiculo_estado ON flota.vehiculo (estado) WHERE activo;

CREATE TRIGGER trg_vehiculo_actualizado
    BEFORE UPDATE ON flota.vehiculo
    FOR EACH ROW EXECUTE FUNCTION central.f_actualizar_timestamp();

-- ── Agencias ──────────────────────────────────────────────────
-- Sub-entidad de una organizacion (cooperativa). Una cooperativa
-- puede tener varias agencias (Bahía, Manta, Calceta...).

CREATE TABLE flota.agencia (
    agencia_id  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    org_id      BIGINT NOT NULL
                    REFERENCES central.organizacion(org_id) ON DELETE RESTRICT,
    nombre      TEXT NOT NULL,
    direccion   TEXT,
    activa      BOOLEAN NOT NULL DEFAULT true,
    creado_en   TIMESTAMPTZ NOT NULL DEFAULT now(),

    UNIQUE (org_id, nombre)
);

COMMENT ON TABLE flota.agencia IS
    'Sucursal o agencia de una cooperativa/banco (org). Una moto se asigna a una agencia concreta, no solo a la org.';

CREATE INDEX ix_agencia_org ON flota.agencia (org_id);

-- ── Asignaciones (append-only) ────────────────────────────────
-- Cada fila = un período de asignación. fecha_fin IS NULL = vigente.
-- Al crear una nueva asignación, el servicio cierra la anterior
-- dentro de una transacción (UPDATE SET fecha_fin + INSERT).

CREATE TABLE flota.asignacion_moto (
    asignacion_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vehiculo_id     BIGINT NOT NULL REFERENCES flota.vehiculo(vehiculo_id) ON DELETE RESTRICT,
    org_id          BIGINT NOT NULL REFERENCES central.organizacion(org_id) ON DELETE RESTRICT,
    agencia_id      BIGINT REFERENCES flota.agencia(agencia_id) ON DELETE RESTRICT,
    conductor       TEXT NOT NULL,
    fecha_inicio    DATE NOT NULL,
    fecha_fin       DATE,
    motivo_cambio   TEXT,
    usuario_id      BIGINT REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    creado_en       TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT chk_fechas_asignacion CHECK (
        fecha_fin IS NULL OR fecha_fin >= fecha_inicio)
);

COMMENT ON TABLE flota.asignacion_moto IS
    'Historial de asignaciones de cada vehículo. Una sola fila con fecha_fin IS NULL = asignación vigente. Append-only: el trigger bloquea UPDATE y DELETE.';
COMMENT ON COLUMN flota.asignacion_moto.fecha_fin IS
    'NULL = asignación vigente. Al registrar una nueva, el servicio setea fecha_fin en la anterior (única excepción al append-only, via UPDATE controlado por el servicio).';

CREATE INDEX ix_asignacion_vigente ON flota.asignacion_moto (vehiculo_id)
    WHERE fecha_fin IS NULL;
CREATE INDEX ix_asignacion_org     ON flota.asignacion_moto (org_id);
CREATE INDEX ix_asignacion_fechas  ON flota.asignacion_moto (vehiculo_id, fecha_inicio DESC);

-- El UPDATE solo está permitido para setear fecha_fin (cierre controlado).
-- DELETE siempre bloqueado.
CREATE OR REPLACE FUNCTION flota.f_asignacion_inmutable()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'flota.asignacion_moto: DELETE no permitido (append-only)';
    END IF;
    -- Solo se permite UPDATE para cerrar la asignación (fecha_fin)
    IF TG_OP = 'UPDATE' THEN
        IF OLD.fecha_fin IS NOT NULL THEN
            RAISE EXCEPTION 'flota.asignacion_moto: ya está cerrada (fecha_fin = %)', OLD.fecha_fin;
        END IF;
        IF NEW.fecha_fin IS NULL THEN
            RAISE EXCEPTION 'flota.asignacion_moto: UPDATE solo para setear fecha_fin';
        END IF;
        -- Solo fecha_fin y nada más puede cambiar
        IF NEW.vehiculo_id  <> OLD.vehiculo_id  OR
           NEW.org_id       <> OLD.org_id        OR
           NEW.conductor     <> OLD.conductor    OR
           NEW.fecha_inicio  <> OLD.fecha_inicio THEN
            RAISE EXCEPTION 'flota.asignacion_moto: solo se puede cambiar fecha_fin';
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_asignacion_inmutable
    BEFORE UPDATE OR DELETE ON flota.asignacion_moto
    FOR EACH ROW EXECUTE FUNCTION flota.f_asignacion_inmutable();

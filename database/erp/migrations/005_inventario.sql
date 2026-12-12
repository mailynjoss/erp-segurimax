-- ============================================================
-- 005_inventario.sql
-- Schema INVENTARIO: productos, stock, kardex (append-only),
-- compras, traslados, órdenes de trabajo.
-- ============================================================

-- ── Productos ─────────────────────────────────────────────────

CREATE TABLE inventario.producto (
    producto_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    codigo              TEXT NOT NULL UNIQUE,
    nombre              TEXT NOT NULL,
    categoria           TEXT NOT NULL DEFAULT 'NO DEFINIDO',
    marca               TEXT NOT NULL DEFAULT 'NO DEFINIDO',
    pvp                 NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (pvp >= 0),
    stock_minimo        INT NOT NULL DEFAULT 0 CHECK (stock_minimo >= 0),
    stock_critico       INT CHECK (stock_critico >= 0),
    consumo_mensual_avg NUMERIC(8,2) CHECK (consumo_mensual_avg >= 0),
    activo              BOOLEAN NOT NULL DEFAULT true,
    creado_en           TIMESTAMPTZ NOT NULL DEFAULT now(),
    actualizado_en      TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE inventario.producto IS
    'Catálogo de repuestos/insumos. stock_critico y consumo_mensual_avg alimentan el Flujo C (cálculo de compras).';
COMMENT ON COLUMN inventario.producto.stock_critico IS
    'Nivel bajo el cual se genera alerta crítica. Si NULL, se calcula como stock_minimo * MULTIPLICADOR_STOCK_CRIT.';
COMMENT ON COLUMN inventario.producto.consumo_mensual_avg IS
    'Promedio de consumo mensual (unidades). Recalculado por el servicio cada VENTANA_CONSUMO_MESES meses.';

CREATE INDEX ix_producto_activo ON inventario.producto (activo);

CREATE TRIGGER trg_producto_actualizado
    BEFORE UPDATE ON inventario.producto
    FOR EACH ROW EXECUTE FUNCTION central.f_actualizar_timestamp();

-- ── Stock por bodega ──────────────────────────────────────────

CREATE TABLE inventario.stock (
    stock_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    producto_id BIGINT NOT NULL REFERENCES inventario.producto(producto_id) ON DELETE RESTRICT,
    bodega      TEXT NOT NULL
                    CHECK (bodega IN ('PRINCIPAL', 'MALETA_MANTENIMIENTO')),
    cantidad    INT NOT NULL DEFAULT 0
                    CHECK (cantidad >= 0),

    UNIQUE (producto_id, bodega)
);

COMMENT ON TABLE inventario.stock IS
    'Stock actual por producto y bodega. CHECK cantidad>=0 es la segunda línea de defensa (la primera es el servicio con SELECT FOR UPDATE).';

-- ── Secuencia de documentos ───────────────────────────────────

CREATE SEQUENCE IF NOT EXISTS inventario.documento_seq
    START WITH 142870
    INCREMENT BY 1
    NO CYCLE;

COMMENT ON SEQUENCE inventario.documento_seq IS
    'Secuencia para numerar documentos internos (kardex). Arranca en 142870 para continuar la numeración histórica.';

-- ── Kardex (append-only) ──────────────────────────────────────

CREATE TABLE inventario.kardex (
    kardex_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    empresa     TEXT NOT NULL,
    fecha       DATE NOT NULL,
    tipo        TEXT NOT NULL
                    CHECK (tipo IN (
                        'FACTURA_COMPRA', 'EGRESO_BODEGA',
                        'INGRESO_BODEGA', 'ORDEN_TRABAJO', 'AJUSTE')),
    signo       TEXT NOT NULL CHECK (signo IN ('POSITIVO', 'NEGATIVO')),
    documento   TEXT NOT NULL,
    bodega      TEXT NOT NULL
                    CHECK (bodega IN ('PRINCIPAL', 'MALETA_MANTENIMIENTO')),
    cantidad    NUMERIC(12,2) NOT NULL CHECK (cantidad > 0),
    valor       NUMERIC(12,2) NOT NULL DEFAULT 0,
    observacion TEXT NOT NULL DEFAULT '',
    acumulado   NUMERIC(12,2) NOT NULL,
    producto_id BIGINT NOT NULL REFERENCES inventario.producto(producto_id) ON DELETE RESTRICT,
    usuario_id  BIGINT REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    creado_en   TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE inventario.kardex IS
    'Libro de movimientos de inventario. Append-only: el trigger bloquea UPDATE y DELETE. acumulado = saldo tras el movimiento (calculado por el servicio al insertar, con SELECT FOR UPDATE en stock).';

CREATE INDEX ix_kardex_producto ON inventario.kardex (producto_id);
CREATE INDEX ix_kardex_tipo     ON inventario.kardex (tipo);
CREATE INDEX ix_kardex_documento ON inventario.kardex (documento);
CREATE INDEX ix_kardex_fecha    ON inventario.kardex (fecha DESC);

CREATE OR REPLACE FUNCTION inventario.f_kardex_inmutable()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'inventario.kardex es append-only: % no permitido', TG_OP;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_kardex_inmutable
    BEFORE UPDATE OR DELETE ON inventario.kardex
    FOR EACH ROW EXECUTE FUNCTION inventario.f_kardex_inmutable();

-- ── Compras ───────────────────────────────────────────────────

CREATE TABLE inventario.compra (
    compra_id   BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    factura     TEXT NOT NULL,
    proveedor   TEXT NOT NULL DEFAULT '',
    fecha       DATE NOT NULL,
    observacion TEXT NOT NULL DEFAULT '',
    usuario_id  BIGINT REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    creado_en   TIMESTAMPTZ NOT NULL DEFAULT now(),

    UNIQUE (factura, proveedor)
);

COMMENT ON TABLE inventario.compra IS
    'Cabecera de una factura de compra. Unique (factura, proveedor) evita duplicados del mismo proveedor.';

CREATE TABLE inventario.compra_detalle (
    detalle_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    compra_id       BIGINT NOT NULL REFERENCES inventario.compra(compra_id) ON DELETE CASCADE,
    producto_id     BIGINT NOT NULL REFERENCES inventario.producto(producto_id) ON DELETE RESTRICT,
    cantidad        INT NOT NULL CHECK (cantidad > 0),
    costo_unitario  NUMERIC(12,2) NOT NULL CHECK (costo_unitario >= 0)
);

-- ── Traslados ─────────────────────────────────────────────────

CREATE TABLE inventario.traslado (
    traslado_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    producto_id         BIGINT NOT NULL REFERENCES inventario.producto(producto_id) ON DELETE RESTRICT,
    cantidad            INT NOT NULL CHECK (cantidad > 0),
    responsable         TEXT NOT NULL DEFAULT '',
    observacion         TEXT NOT NULL DEFAULT '',
    documento_egreso    TEXT NOT NULL,
    documento_ingreso   TEXT NOT NULL,
    fecha               DATE NOT NULL,
    usuario_id          BIGINT REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    creado_en           TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE inventario.traslado IS
    'Movimiento PRINCIPAL → MALETA_MANTENIMIENTO. Genera dos líneas de kardex (egreso + ingreso).';

-- ── Órdenes de Trabajo ────────────────────────────────────────

CREATE TABLE inventario.orden_trabajo (
    orden_id                    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    numero                      TEXT NOT NULL,
    placa                       TEXT NOT NULL DEFAULT '',
    vehiculo_id                 BIGINT REFERENCES flota.vehiculo(vehiculo_id) ON DELETE SET NULL,
    tecnico                     TEXT NOT NULL DEFAULT '',
    observacion                 TEXT NOT NULL DEFAULT '',
    fecha                       DATE NOT NULL,
    km                          INT CHECK (km >= 0),
    km_anterior                 INT CHECK (km_anterior >= 0),

    -- Servicios fijos (RF-28)
    sv_filtro_aire              BOOLEAN NOT NULL DEFAULT true,
    sv_lubric_cadena            BOOLEAN NOT NULL DEFAULT true,
    sv_freno_delantero          BOOLEAN NOT NULL DEFAULT true,
    sv_freno_trasero            BOOLEAN NOT NULL DEFAULT true,
    sv_engrase_general          BOOLEAN NOT NULL DEFAULT true,

    -- Mediciones (RF-29)
    med_mm_delantera            NUMERIC(5,2),
    med_mm_trasera              NUMERIC(5,2),
    med_bateria                 NUMERIC(5,2),
    med_compresion              INT,
    med_bujia                   INT,

    -- Servicios variables (RF-30)
    sv_cambio_aceite            BOOLEAN NOT NULL DEFAULT false,
    sv_tipo_aceite              TEXT,
    sv_cambio_tubo              BOOLEAN NOT NULL DEFAULT false,
    sv_llanta_delantera         BOOLEAN NOT NULL DEFAULT false,
    sv_llanta_trasera           BOOLEAN NOT NULL DEFAULT false,
    sv_kit_arrastre             BOOLEAN NOT NULL DEFAULT false,

    -- Evidencia y cierre (RF-31)
    foto_odometro_url           TEXT,
    foto_adicional_url          TEXT,
    llanta_pendiente_conductor  BOOLEAN NOT NULL DEFAULT false,

    -- Control de flujo
    lista_para_cerrar           BOOLEAN NOT NULL DEFAULT false,
    origen_manual               BOOLEAN NOT NULL DEFAULT true,

    usuario_id                  BIGINT REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    creado_en                   TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT chk_km_coherente CHECK (
        km IS NULL OR km_anterior IS NULL OR km >= km_anterior)
);

COMMENT ON TABLE inventario.orden_trabajo IS
    'Orden de trabajo de mantenimiento. vehiculo_id vincula al módulo flota. lista_para_cerrar y origen_manual son flags del Flujo A/C.';

CREATE INDEX ix_ot_vehiculo ON inventario.orden_trabajo (vehiculo_id);
CREATE INDEX ix_ot_fecha    ON inventario.orden_trabajo (fecha DESC);
CREATE INDEX ix_ot_placa    ON inventario.orden_trabajo (placa);

CREATE TABLE inventario.orden_trabajo_detalle (
    detalle_id  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    orden_id    BIGINT NOT NULL
                    REFERENCES inventario.orden_trabajo(orden_id) ON DELETE CASCADE,
    producto_id BIGINT NOT NULL
                    REFERENCES inventario.producto(producto_id) ON DELETE RESTRICT,
    cantidad    INT NOT NULL CHECK (cantidad > 0)
);

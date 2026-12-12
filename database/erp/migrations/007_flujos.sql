-- ============================================================
-- 007_flujos.sql
-- Tablas necesarias para los Flujos A, B y C del negocio:
--   - central.parametro_config  → parámetros configurables
--   - flota.vehiculo_documento  → documentos del vehículo (Flujo A)
--   - inventario.novedad        → novedades con escalada (Flujo B)
--   - inventario.novedad_evento → auditoría de cambios de urgencia
--   - inventario.solicitud_compra       → proceso de compra (Flujo C)
--   - inventario.solicitud_compra_linea → detalle de la solicitud
-- ============================================================

-- ── Parámetros configurables (Flujos A, B y C) ───────────────
-- Clave/valor tipado por organización. Los valores de SERLOGIN
-- (org_id=1) son los defaults globales. Una coop podría
-- sobreescribir su propio UMBRAL_AVISO si el negocio lo requiere.

CREATE TABLE central.parametro_config (
    param_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    org_id      BIGINT NOT NULL
                    REFERENCES central.organizacion(org_id) ON DELETE CASCADE,
    clave       TEXT NOT NULL,
    valor       TEXT NOT NULL,
    tipo        TEXT NOT NULL DEFAULT 'numero'
                    CHECK (tipo IN ('numero', 'booleano', 'texto')),
    descripcion TEXT NOT NULL DEFAULT '',
    editado_en  TIMESTAMPTZ NOT NULL DEFAULT now(),
    editado_por BIGINT REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,

    UNIQUE (org_id, clave)
);

COMMENT ON TABLE central.parametro_config IS
    'Parámetros operacionales del sistema (umbrales, ciclos, multiplicadores). Clave única por organización. org_id=1 = defaults globales de SERLOGIN.';
COMMENT ON COLUMN central.parametro_config.tipo IS
    'numero | booleano | texto. La aplicación casteará valor al tipo correspondiente.';

CREATE INDEX ix_param_org ON central.parametro_config (org_id);

-- Seed de parámetros iniciales para SERLOGIN (org_id = 1)
INSERT INTO central.parametro_config (org_id, clave, valor, tipo, descripcion) VALUES
-- Flujo A — Estado del vehículo
(1, 'UMBRAL_AVISO',               '0.80', 'numero',  'Fracción del ciclo de km/días que activa aviso preventivo'),
(1, 'KM_CICLO',                   '3000', 'numero',  'Kilómetros entre servicios de mantenimiento'),
(1, 'DIAS_CICLO',                 '90',   'numero',  'Días máximos entre servicios de mantenimiento'),
(1, 'UMBRAL_CRITICO_MULT',        '2.0',  'numero',  'Multiplicador sobre el ciclo para considerar estado crítico'),
(1, 'DIAS_SIN_ORDEN_ALERTA',      '60',   'numero',  'Días sin OT para generar alerta'),
(1, 'DIAS_SIN_ORDEN_NO_OP',       '90',   'numero',  'Días sin OT para pasar vehículo a NO_OPERATIVA'),
-- Flujo B — Novedades
(1, 'REPETICIONES_ESCALA_EMERGENCIA', '2', 'numero', 'Cuántas novedades repetidas de un vehículo disparan escalada a EMERGENCIA'),
(1, 'DIAS_REVISION_NOVEDAD_ABIERTA', '45', 'numero', 'Días con novedad abierta sin OT que disparan alerta de revisión'),
-- Flujo C — Compras
(1, 'VENTANA_CONSUMO_MESES',      '6',    'numero',  'Meses de historial para calcular consumo mensual promedio'),
(1, 'MULTIPLICADOR_STOCK_MIN',    '1.5',  'numero',  'Factor sobre consumo promedio para calcular stock mínimo sugerido'),
(1, 'MULTIPLICADOR_STOCK_CRIT',   '0.5',  'numero',  'Factor sobre stock mínimo para definir stock crítico');

-- ── Documentos del vehículo (Flujo A) ────────────────────────
-- SOAT, matrícula, revisión técnica, seguro, etc.
-- El índice ix_vehiculo_doc_vencimiento permite alertas de vencimiento
-- sin full-scan.

CREATE TABLE flota.vehiculo_documento (
    doc_id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vehiculo_id         BIGINT NOT NULL
                            REFERENCES flota.vehiculo(vehiculo_id) ON DELETE RESTRICT,
    tipo                TEXT NOT NULL
                            CHECK (tipo IN ('soat', 'matricula', 'revision_tecnica', 'seguro', 'otro')),
    numero              TEXT,
    fecha_emision       DATE,
    fecha_vencimiento   DATE,
    url_archivo         TEXT,
    activo              BOOLEAN NOT NULL DEFAULT true,
    creado_en           TIMESTAMPTZ NOT NULL DEFAULT now(),
    actualizado_en      TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT chk_doc_fechas CHECK (
        fecha_vencimiento IS NULL
        OR fecha_emision   IS NULL
        OR fecha_vencimiento >= fecha_emision)
);

COMMENT ON TABLE flota.vehiculo_documento IS
    'Documentos legales del vehículo (SOAT, matrícula, etc.). El índice ix_vehiculo_doc_vencimiento soporta alertas de documentos próximos a vencer.';

CREATE INDEX ix_vehiculo_doc_vencimiento
    ON flota.vehiculo_documento (fecha_vencimiento ASC)
    WHERE activo AND fecha_vencimiento IS NOT NULL;

CREATE INDEX ix_vehiculo_doc_vehiculo
    ON flota.vehiculo_documento (vehiculo_id);

CREATE TRIGGER trg_vehiculo_doc_actualizado
    BEFORE UPDATE ON flota.vehiculo_documento
    FOR EACH ROW EXECUTE FUNCTION central.f_actualizar_timestamp();

-- ── Novedades (Flujo B) ───────────────────────────────────────
-- Una novedad es un incidente reportado sobre un vehículo.
-- Estado: abierta → en_gestion → cerrada.
-- Urgencia: por defecto EMERGENCIA; solo SUPERVISOR/ADMIN puede bajarla.
-- El cierre se produce al vincular una OT (orden_cierre_id).
-- Los cambios de urgencia quedan en novedad_evento (append-only).

CREATE TABLE inventario.novedad (
    novedad_id      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    vehiculo_id     BIGINT NOT NULL
                        REFERENCES flota.vehiculo(vehiculo_id) ON DELETE RESTRICT,
    org_id          BIGINT NOT NULL
                        REFERENCES central.organizacion(org_id) ON DELETE RESTRICT,
    tipo            TEXT NOT NULL
                        CHECK (tipo IN ('mecanica', 'electrica', 'accidente', 'robo', 'otro')),
    urgencia        TEXT NOT NULL DEFAULT 'EMERGENCIA'
                        CHECK (urgencia IN ('INFORMATIVA', 'URGENTE', 'EMERGENCIA')),
    descripcion     TEXT NOT NULL,
    estado          TEXT NOT NULL DEFAULT 'abierta'
                        CHECK (estado IN ('abierta', 'en_gestion', 'cerrada')),
    orden_cierre_id BIGINT
                        REFERENCES inventario.orden_trabajo(orden_id) ON DELETE SET NULL,
    reportado_por   BIGINT
                        REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    creado_en       TIMESTAMPTZ NOT NULL DEFAULT now(),
    actualizado_en  TIMESTAMPTZ NOT NULL DEFAULT now(),
    cerrado_en      TIMESTAMPTZ,

    CONSTRAINT chk_novedad_cierre CHECK (
        (estado = 'cerrada') = (cerrado_en IS NOT NULL))
);

COMMENT ON TABLE inventario.novedad IS
    'Registro de incidentes por vehículo. Urgencia default EMERGENCIA — solo ROL supervisor/admin puede bajarla (validación en aplicación). El cierre lo dispara una OT (orden_cierre_id). Flujo B.';
COMMENT ON COLUMN inventario.novedad.urgencia IS
    'EMERGENCIA (default) | URGENTE | INFORMATIVA. Cambios auditados en novedad_evento. Solo SUPERVISOR/ADMIN puede disminuir la urgencia.';

CREATE INDEX ix_novedad_vehiculo ON inventario.novedad (vehiculo_id, creado_en DESC);
CREATE INDEX ix_novedad_abierta  ON inventario.novedad (vehiculo_id)
    WHERE estado IN ('abierta', 'en_gestion');
CREATE INDEX ix_novedad_org      ON inventario.novedad (org_id);

CREATE TRIGGER trg_novedad_actualizado
    BEFORE UPDATE ON inventario.novedad
    FOR EACH ROW EXECUTE FUNCTION central.f_actualizar_timestamp();

-- Bitácora de cambios de urgencia y estado (append-only)
CREATE TABLE inventario.novedad_evento (
    evento_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    novedad_id        BIGINT NOT NULL
                          REFERENCES inventario.novedad(novedad_id) ON DELETE RESTRICT,
    tipo              TEXT NOT NULL
                          CHECK (tipo IN (
                              'creacion', 'cambio_urgencia',
                              'cambio_estado', 'comentario')),
    urgencia_anterior TEXT,
    urgencia_nueva    TEXT,
    estado_anterior   TEXT,
    estado_nuevo      TEXT,
    comentario        TEXT,
    actor_id          BIGINT
                          REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    ocurrido_en       TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE inventario.novedad_evento IS
    'Auditoría append-only de cada cambio en una novedad. Cada bajada de urgencia por SUPERVISOR queda registrada con actor_id. Flujo B.';

CREATE INDEX ix_novedad_evento_novedad ON inventario.novedad_evento (novedad_id, ocurrido_en DESC);

CREATE OR REPLACE FUNCTION inventario.f_novedad_evento_inmutable()
RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'inventario.novedad_evento es append-only: % no permitido', TG_OP;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_novedad_evento_inmutable
    BEFORE UPDATE OR DELETE ON inventario.novedad_evento
    FOR EACH ROW EXECUTE FUNCTION inventario.f_novedad_evento_inmutable();

-- ── Solicitudes de compra (Flujo C) ──────────────────────────
-- Ciclo: OPERADOR crea borrador → envía a SUPERVISOR (pendiente)
--        → SUPERVISOR aprueba/rechaza → ADMIN emite al proveedor
--        → BODEGA registra ingreso (genera compra real + kardex)
-- origen: 'manual' = creada por operador; 'automatico' = generada
--         por el servicio al detectar stock crítico.

CREATE TABLE inventario.solicitud_compra (
    solicitud_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    org_id          BIGINT NOT NULL
                        REFERENCES central.organizacion(org_id) ON DELETE RESTRICT,
    origen          TEXT NOT NULL DEFAULT 'manual'
                        CHECK (origen IN ('manual', 'automatico')),
    estado          TEXT NOT NULL DEFAULT 'borrador'
                        CHECK (estado IN (
                            'borrador', 'pendiente', 'aprobada',
                            'rechazada', 'emitida', 'recibida')),
    observacion     TEXT NOT NULL DEFAULT '',
    solicitado_por  BIGINT
                        REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    aprobado_por    BIGINT
                        REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    aprobado_en     TIMESTAMPTZ,
    rechazado_por   BIGINT
                        REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    rechazado_en    TIMESTAMPTZ,
    motivo_rechazo  TEXT,
    emitido_por     BIGINT
                        REFERENCES central.usuario(usuario_id) ON DELETE SET NULL,
    emitido_en      TIMESTAMPTZ,
    compra_id       BIGINT
                        REFERENCES inventario.compra(compra_id) ON DELETE SET NULL,
    creado_en       TIMESTAMPTZ NOT NULL DEFAULT now(),
    actualizado_en  TIMESTAMPTZ NOT NULL DEFAULT now(),

    CONSTRAINT chk_solicitud_aprobacion CHECK (
        (estado IN ('aprobada', 'emitida', 'recibida')) =
        (aprobado_por IS NOT NULL AND aprobado_en IS NOT NULL)),

    CONSTRAINT chk_solicitud_rechazo CHECK (
        (estado = 'rechazada') =
        (rechazado_por IS NOT NULL AND motivo_rechazo IS NOT NULL))
);

COMMENT ON TABLE inventario.solicitud_compra IS
    'Proceso de compra de repuestos. Ciclo: borrador→pendiente→aprobada→emitida→recibida. compra_id se llena al recibir mercadería (Flujo C). origen=automatico si lo generó el detector de stock crítico.';

CREATE INDEX ix_solicitud_estado ON inventario.solicitud_compra (estado);
CREATE INDEX ix_solicitud_org    ON inventario.solicitud_compra (org_id);

CREATE TRIGGER trg_solicitud_actualizado
    BEFORE UPDATE ON inventario.solicitud_compra
    FOR EACH ROW EXECUTE FUNCTION central.f_actualizar_timestamp();

-- Líneas de la solicitud (productos + cantidades)
CREATE TABLE inventario.solicitud_compra_linea (
    linea_id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    solicitud_id        BIGINT NOT NULL
                            REFERENCES inventario.solicitud_compra(solicitud_id) ON DELETE CASCADE,
    producto_id         BIGINT NOT NULL
                            REFERENCES inventario.producto(producto_id) ON DELETE RESTRICT,
    cantidad_solicitada INT NOT NULL CHECK (cantidad_solicitada > 0),
    cantidad_aprobada   INT          CHECK (cantidad_aprobada >= 0),
    costo_estimado      NUMERIC(12,2) CHECK (costo_estimado >= 0),
    reservado           BOOLEAN NOT NULL DEFAULT false,

    UNIQUE (solicitud_id, producto_id)
);

COMMENT ON TABLE inventario.solicitud_compra_linea IS
    'Detalle de cada solicitud. reservado=true indica que el stock aprobado está bloqueado para esta OT y requiere SUPERVISOR para liberar (Flujo C regla 15).';

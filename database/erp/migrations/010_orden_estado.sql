-- ============================================================
-- 010_orden_estado.sql
-- Añade ciclo de vida completo a inventario.orden_trabajo:
--   estado, fecha_cierre, cerrado_por, actualizado_en.
-- Corrige orden_trabajo_detalle: agrega costo_unitario.
-- Reemplaza el flag lista_para_cerrar por el estado formal.
-- ============================================================

-- ── 1. Ciclo de vida de la OT ─────────────────────────────────
--
-- borrador     → OT creada pero no enviada al técnico aún.
--                Puede editarse libremente. Stock NO descontado.
-- abierta      → Enviada al técnico. Stock descontado de maleta.
--                Solo puede editarse con permiso de SUPERVISOR.
-- en_proceso   → Técnico confirmó que está trabajando en ella.
-- cerrada      → Trabajo completado. km_actuales del vehículo
--                actualizado. OT inmutable desde este punto.
-- cancelada    → Anulada antes de cerrar. Stock devuelto a maleta
--                si había sido descontado.
--
-- Transiciones válidas (controladas por la app):
--   borrador   → abierta      (OPERADOR envía)
--   abierta    → en_proceso   (TECNICO confirma)
--   abierta    → cancelada    (SUPERVISOR cancela)
--   en_proceso → cerrada      (SUPERVISOR/ADMIN cierra)
--   en_proceso → cancelada    (SUPERVISOR cancela)

ALTER TABLE inventario.orden_trabajo
    ADD COLUMN estado TEXT NOT NULL DEFAULT 'borrador'
        CHECK (estado IN ('borrador', 'abierta', 'en_proceso', 'cerrada', 'cancelada'));

ALTER TABLE inventario.orden_trabajo
    ADD COLUMN fecha_cierre TIMESTAMPTZ;

ALTER TABLE inventario.orden_trabajo
    ADD COLUMN cerrado_por BIGINT
        REFERENCES central.usuario(usuario_id) ON DELETE SET NULL;

ALTER TABLE inventario.orden_trabajo
    ADD COLUMN cancelado_por BIGINT
        REFERENCES central.usuario(usuario_id) ON DELETE SET NULL;

ALTER TABLE inventario.orden_trabajo
    ADD COLUMN motivo_cancelacion TEXT;

ALTER TABLE inventario.orden_trabajo
    ADD COLUMN actualizado_en TIMESTAMPTZ NOT NULL DEFAULT now();

-- Coherencia estado ↔ fecha_cierre
ALTER TABLE inventario.orden_trabajo
    ADD CONSTRAINT chk_ot_cierre_coherente CHECK (
        (estado = 'cerrada') = (fecha_cierre IS NOT NULL AND cerrado_por IS NOT NULL)
    );

-- Coherencia estado ↔ cancelación
ALTER TABLE inventario.orden_trabajo
    ADD CONSTRAINT chk_ot_cancelacion_coherente CHECK (
        (estado = 'cancelada') = (cancelado_por IS NOT NULL AND motivo_cancelacion IS NOT NULL)
    );

-- El técnico (texto libre) está bien para el nombre impreso.
-- Pero también conviene saber si el técnico es usuario del sistema.
ALTER TABLE inventario.orden_trabajo
    ADD COLUMN tecnico_usuario_id BIGINT
        REFERENCES central.usuario(usuario_id) ON DELETE SET NULL;

COMMENT ON COLUMN inventario.orden_trabajo.tecnico IS
    'Nombre del técnico para impresión en el documento. Puede ser externo (texto libre).';
COMMENT ON COLUMN inventario.orden_trabajo.tecnico_usuario_id IS
    'FK al usuario interno que ejecuta la OT. NULL si el técnico es externo o no está registrado.';
COMMENT ON COLUMN inventario.orden_trabajo.estado IS
    'borrador | abierta | en_proceso | cerrada | cancelada. Stock se desconta al pasar a abierta.';
COMMENT ON COLUMN inventario.orden_trabajo.lista_para_cerrar IS
    'LEGACY: flag de flujo anterior. Ahora el ciclo usa estado. Mantener por compatibilidad con el frontend viejo.';

-- Trigger de timestamp automático
CREATE TRIGGER trg_ot_actualizado
    BEFORE UPDATE ON inventario.orden_trabajo
    FOR EACH ROW EXECUTE FUNCTION central.f_actualizar_timestamp();

-- Índices para consultas frecuentes del ciclo de vida
CREATE INDEX ix_ot_estado ON inventario.orden_trabajo (estado);

CREATE INDEX ix_ot_estado_org ON inventario.orden_trabajo (estado, org_id)
    WHERE estado IN ('borrador', 'abierta', 'en_proceso');

COMMENT ON INDEX inventario.ix_ot_estado_org IS
    'Índice parcial para el tablero: OT activas por organización (excluye cerradas y canceladas).';

-- ── 2. Costo unitario en el detalle ──────────────────────────
-- Sin costo_unitario no hay forma de calcular el valor del egreso
-- de maleta en el kardex sin volver a buscar el pvp del producto.
-- Al insertar el detalle se debe copiar el pvp del producto
-- (precio de costo del momento, no el actual).

ALTER TABLE inventario.orden_trabajo_detalle
    ADD COLUMN costo_unitario NUMERIC(12,2) NOT NULL DEFAULT 0
        CHECK (costo_unitario >= 0);

ALTER TABLE inventario.orden_trabajo_detalle
    ADD COLUMN costo_total NUMERIC(12,4) GENERATED ALWAYS AS
        (cantidad * costo_unitario) STORED;

COMMENT ON COLUMN inventario.orden_trabajo_detalle.costo_unitario IS
    'Costo del producto al momento de la OT (copia del pvp). Inmutable después de insertar.';
COMMENT ON COLUMN inventario.orden_trabajo_detalle.costo_total IS
    'Columna generada: cantidad * costo_unitario. Se recalcula automáticamente.';

-- ── 3. Vista de OT activas con datos del vehículo ────────────
-- El tablero y la lista de órdenes siempre muestran esto junto.

CREATE OR REPLACE VIEW inventario.v_orden_activa AS
SELECT
    ot.orden_id,
    ot.numero,
    ot.estado,
    ot.fecha,
    ot.placa,
    ot.tecnico,
    ot.km,
    ot.km_anterior,
    ot.org_id,
    ot.vehiculo_id,
    ot.usuario_id,
    ot.creado_en,
    ot.actualizado_en,
    v.marca,
    v.modelo,
    v.estado AS vehiculo_estado,
    COALESCE(SUM(d.costo_total), 0) AS costo_total_ot
FROM inventario.orden_trabajo ot
LEFT JOIN flota.vehiculo v ON v.vehiculo_id = ot.vehiculo_id
LEFT JOIN inventario.orden_trabajo_detalle d ON d.orden_id = ot.orden_id
WHERE ot.estado IN ('borrador', 'abierta', 'en_proceso')
GROUP BY
    ot.orden_id, ot.numero, ot.estado, ot.fecha, ot.placa, ot.tecnico,
    ot.km, ot.km_anterior, ot.org_id, ot.vehiculo_id, ot.usuario_id,
    ot.creado_en, ot.actualizado_en,
    v.marca, v.modelo, v.estado;

COMMENT ON VIEW inventario.v_orden_activa IS
    'OT no terminadas (borrador/abierta/en_proceso) con datos del vehículo y costo acumulado del detalle.';

-- ── 4. Vista de historial de OT por vehículo ─────────────────

CREATE OR REPLACE VIEW inventario.v_historial_ot AS
SELECT
    ot.orden_id,
    ot.numero,
    ot.estado,
    ot.fecha,
    ot.fecha_cierre,
    ot.placa,
    ot.vehiculo_id,
    ot.km,
    ot.km_anterior,
    ot.km - ot.km_anterior                       AS km_recorridos,
    ot.org_id,
    COALESCE(SUM(d.costo_total), 0)               AS costo_total_ot,
    COUNT(d.detalle_id)                           AS num_productos
FROM inventario.orden_trabajo ot
LEFT JOIN inventario.orden_trabajo_detalle d ON d.orden_id = ot.orden_id
WHERE ot.estado = 'cerrada'
GROUP BY
    ot.orden_id, ot.numero, ot.estado, ot.fecha, ot.fecha_cierre,
    ot.placa, ot.vehiculo_id, ot.km, ot.km_anterior, ot.org_id;

COMMENT ON VIEW inventario.v_historial_ot IS
    'Historial de OT cerradas con km recorridos entre servicios y costo total. Base del Flujo A (ciclo de mantenimiento).';

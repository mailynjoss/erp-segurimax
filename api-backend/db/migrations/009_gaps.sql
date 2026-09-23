-- ============================================================
-- 009_gaps.sql
-- Cierra los huecos estructurales identificados en la revisión
-- profunda del schema. Todos los cambios son seguros en una BD
-- que solo tiene datos de seed.
-- ============================================================

-- ── Gap 1: flota.vehiculo sin org_id ─────────────────────────
-- Un vehículo pertenece a una organización (la cooperativa dueña
-- o a SERLOGIN si la flota es propia). Sin org_id no hay forma
-- de filtrar la flota por tenant sin hacer JOIN con asignaciones.

ALTER TABLE flota.vehiculo
    ADD COLUMN org_id BIGINT
        REFERENCES central.organizacion(org_id) ON DELETE RESTRICT;

CREATE INDEX ix_vehiculo_org ON flota.vehiculo (org_id)
    WHERE org_id IS NOT NULL;

COMMENT ON COLUMN flota.vehiculo.org_id IS
    'Organización propietaria del vehículo. NULL mientras no esté asignada a ningún tenant (recién ingresada).';

-- ── Gap 2: inventario.orden_trabajo sin org_id ───────────────
-- Una OT se origina desde una cooperativa concreta. Sin org_id
-- hay que hacer JOIN vehiculo → asignacion_moto para saberlo.

ALTER TABLE inventario.orden_trabajo
    ADD COLUMN org_id BIGINT
        REFERENCES central.organizacion(org_id) ON DELETE RESTRICT;

CREATE INDEX ix_ot_org ON inventario.orden_trabajo (org_id)
    WHERE org_id IS NOT NULL;

COMMENT ON COLUMN inventario.orden_trabajo.org_id IS
    'Organización que solicita la OT. Permite filtrar historial de mantenimiento por tenant directamente.';

-- ── Gap 3: inventario.compra sin org_id ──────────────────────
-- Una factura de compra la realiza SERLOGIN (org_id=1 casi
-- siempre), pero en el futuro una cooperativa podría gestionar
-- su propia compra. Tener org_id desde el inicio lo soporta.

ALTER TABLE inventario.compra
    ADD COLUMN org_id BIGINT
        REFERENCES central.organizacion(org_id) ON DELETE RESTRICT;

CREATE INDEX ix_compra_org ON inventario.compra (org_id)
    WHERE org_id IS NOT NULL;

COMMENT ON COLUMN inventario.compra.org_id IS
    'Organización que realiza la compra. Actualmente siempre SERLOGIN (org_id=1).';

-- ── Gap 4: inventario.traslado sin org_id ────────────────────

ALTER TABLE inventario.traslado
    ADD COLUMN org_id BIGINT
        REFERENCES central.organizacion(org_id) ON DELETE RESTRICT;

-- ── Gap 5: inventario.kardex.empresa es TEXT libre ───────────
-- El campo empresa era un legado de texto libre. Se reemplaza por
-- org_id FK para mantener trazabilidad multi-tenant consistente.
-- Se conserva empresa como TEXT legacy si ya hay datos históricos,
-- pero se añade org_id como la referencia canónica.

ALTER TABLE inventario.kardex
    ADD COLUMN org_id BIGINT
        REFERENCES central.organizacion(org_id) ON DELETE RESTRICT;

CREATE INDEX ix_kardex_org ON inventario.kardex (org_id)
    WHERE org_id IS NOT NULL;

COMMENT ON COLUMN inventario.kardex.empresa IS
    'LEGACY: texto libre del sistema anterior. Reemplazado por org_id. Mantener para compatibilidad histórica.';
COMMENT ON COLUMN inventario.kardex.org_id IS
    'Organización a la que pertenece el movimiento. Canónico desde 009_gaps.sql.';

-- ── Gap 6: kardex.fecha es DATE, no TIMESTAMPTZ ───────────────
-- Dos movimientos en el mismo día no tienen orden determinístico
-- entre sí. TIMESTAMPTZ permite ORDER BY fecha preciso y es
-- coherente con el resto del schema (creado_en es TIMESTAMPTZ).
-- El campo kardex_id (secuencial) también da orden, pero la fecha
-- de negocio debe tener precisión de hora.

ALTER TABLE inventario.kardex
    ALTER COLUMN fecha TYPE TIMESTAMPTZ USING fecha::TIMESTAMPTZ;

COMMENT ON COLUMN inventario.kardex.fecha IS
    'Fecha y hora del movimiento (TIMESTAMPTZ). Antes era DATE; migrado en 009_gaps.sql.';

-- ── Gap 7: rol_permiso.permiso_id FK debe ser RESTRICT ────────
-- Si se borra un permiso del catálogo, CASCADE lo elimina de todos
-- los roles sin dejar traza. RESTRICT fuerza a desasignar primero.

ALTER TABLE central.rol_permiso
    DROP CONSTRAINT rol_permiso_permiso_id_fkey;

ALTER TABLE central.rol_permiso
    ADD CONSTRAINT rol_permiso_permiso_id_fkey
    FOREIGN KEY (permiso_id) REFERENCES central.permiso(permiso_id) ON DELETE RESTRICT;

-- ── Gap 8: traslado sin FK a orden_trabajo ────────────────────
-- Un traslado suele originarse por una OT (se lleva la maleta
-- al mecánico). Sin FK la trazabilidad es solo por texto libre.

ALTER TABLE inventario.traslado
    ADD COLUMN orden_id BIGINT
        REFERENCES inventario.orden_trabajo(orden_id) ON DELETE SET NULL;

COMMENT ON COLUMN inventario.traslado.orden_id IS
    'OT que originó el traslado (opcional). Si NULL, fue un traslado manual.';

-- ── Gap 9: purga automática de tokens expirados ───────────────
-- Sin purga, oauth.refresh_token y oauth.token_revocado crecen
-- sin límite. Se crea una función de purga para invocar desde
-- un cron o pg_cron.

CREATE OR REPLACE FUNCTION oauth.f_purgar_tokens_expirados()
RETURNS TABLE(refresh_purgados INT, revocados_purgados INT) AS $$
DECLARE
    n_refresh  INT;
    n_revocado INT;
BEGIN
    DELETE FROM oauth.refresh_token  WHERE expira_en < now();
    GET DIAGNOSTICS n_refresh = ROW_COUNT;

    DELETE FROM oauth.token_revocado WHERE expira_en < now();
    GET DIAGNOSTICS n_revocado = ROW_COUNT;

    RETURN QUERY SELECT n_refresh, n_revocado;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION oauth.f_purgar_tokens_expirados() IS
    'Elimina físicamente los tokens ya expirados de ambas tablas. Llamar una vez al día (cron/pg_cron/job del backend).';

-- ── Gap 10: vista de vehículos con su asignación vigente ─────
-- La consulta más frecuente de la app es "dame los vehículos con
-- su estado y su asignación actual". Normalizarla en una vista
-- evita que cada endpoint repita el mismo LEFT JOIN.

CREATE OR REPLACE VIEW flota.v_vehiculo_vigente AS
SELECT
    v.vehiculo_id,
    v.placa,
    v.numero_unidad,
    v.estado,
    v.marca,
    v.modelo,
    v.km_actuales,
    v.org_id,
    a.asignacion_id,
    a.conductor,
    a.org_id       AS asignacion_org_id,
    a.agencia_id,
    ag.nombre      AS agencia_nombre,
    a.fecha_inicio AS asignacion_desde
FROM flota.vehiculo v
LEFT JOIN flota.asignacion_moto a
       ON a.vehiculo_id = v.vehiculo_id AND a.fecha_fin IS NULL
LEFT JOIN flota.agencia ag
       ON ag.agencia_id = a.agencia_id
WHERE v.activo;

COMMENT ON VIEW flota.v_vehiculo_vigente IS
    'Vehículos activos con su asignación vigente (si existe). No incluye BAJA ni activo=false. Uso: listado principal de flota.';

-- ── Gap 11: vista del stock con alerta por producto ───────────
-- Los endpoints del Flujo C necesitan saber qué productos están
-- bajo stock_critico o stock_minimo para sugerir compras.

CREATE OR REPLACE VIEW inventario.v_stock_alerta AS
SELECT
    p.producto_id,
    p.codigo,
    p.nombre,
    p.categoria,
    p.stock_minimo,
    p.stock_critico,
    p.consumo_mensual_avg,
    COALESCE(SUM(s.cantidad), 0)                              AS stock_total,
    COALESCE(SUM(s.cantidad) FILTER (WHERE s.bodega = 'PRINCIPAL'), 0)            AS stock_principal,
    COALESCE(SUM(s.cantidad) FILTER (WHERE s.bodega = 'MALETA_MANTENIMIENTO'), 0) AS stock_maleta,
    CASE
        WHEN COALESCE(SUM(s.cantidad), 0) <= COALESCE(p.stock_critico, p.stock_minimo * 0.5)
            THEN 'CRITICO'
        WHEN COALESCE(SUM(s.cantidad), 0) <= p.stock_minimo
            THEN 'BAJO'
        ELSE 'OK'
    END AS alerta
FROM inventario.producto p
LEFT JOIN inventario.stock s ON s.producto_id = p.producto_id
WHERE p.activo
GROUP BY p.producto_id;

COMMENT ON VIEW inventario.v_stock_alerta IS
    'Stock total por producto con clasificación de alerta: CRITICO | BAJO | OK. Base del Flujo C (generación de solicitudes de compra).';

-- ── Gap 12: vista del kardex con nombre del producto ─────────
-- El endpoint GET /kardex siempre hace JOIN con producto para
-- mostrar nombre y código. La vista lo pre-resuelve.

CREATE OR REPLACE VIEW inventario.v_kardex AS
SELECT
    k.kardex_id,
    k.fecha,
    k.tipo,
    k.signo,
    k.documento,
    k.bodega,
    k.cantidad,
    k.valor,
    k.acumulado,
    k.observacion,
    k.org_id,
    k.usuario_id,
    k.creado_en,
    p.producto_id,
    p.codigo    AS producto_codigo,
    p.nombre    AS producto_nombre,
    p.categoria AS producto_categoria
FROM inventario.kardex k
JOIN inventario.producto p ON p.producto_id = k.producto_id;

COMMENT ON VIEW inventario.v_kardex IS
    'Kardex enriquecido con datos del producto. Uso principal de la API de movimientos.';

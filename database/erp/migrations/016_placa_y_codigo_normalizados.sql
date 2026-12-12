-- ============================================================
-- 016_placa_y_codigo_normalizados.sql
-- Ajuste del 12/12/2026, a pedido de la revisión del dominio de vehículo y tipo de vehículo.
--   P1  la placa se guarda sin guiones ni espacios y en mayúscula (AAA001): 'AAA001', 'AAA-001' y 'AAA 001'
--       eran tres placas distintas para uq_vehiculo_placa, y la misma moto podía registrarse varias veces.
--   P2  el código de un tipo de vehículo se guarda en minúscula y sin espacios en los extremos: 'moto' y 'MOTO'
--       eran dos tipos distintos para uq_tipo_vehiculo_codigo.
-- Antes de agregar las restricciones se normalizan los datos que ya existen. Si al normalizar dos placas activas
-- o dos códigos quedan iguales, la migración se detiene con un mensaje: se corrigen a mano y se vuelve a correr.
-- Las motos dadas de baja no se tocan (la base no admite cambios en ellas), por eso ck_vehiculo_placa es NOT VALID:
-- vale para todo lo que se escriba desde ahora. Para revertir: DROP CONSTRAINT de las dos restricciones.
-- Para bases con la migración 015; el DDL ya nace así.
-- ============================================================

DO $$
DECLARE r record;
BEGIN
    FOR r IN
        SELECT upper(regexp_replace(placa, '[\s -]', '', 'g')) AS normal, array_agg(placa ORDER BY placa) AS escritas
          FROM flota.vehiculo WHERE deleted_at IS NULL
         GROUP BY 1 HAVING count(*) > 1
    LOOP
        RAISE EXCEPTION 'Al quitar guiones y espacios, estas placas activas quedan iguales (%): %. Corrígelas y vuelve a migrar.', r.normal, r.escritas;
    END LOOP;
    FOR r IN
        SELECT lower(btrim(codigo)) AS normal, array_agg(codigo ORDER BY codigo) AS escritos
          FROM flota.tipo_vehiculo
         GROUP BY 1 HAVING count(*) > 1
    LOOP
        RAISE EXCEPTION 'Estos tipos de vehículo quedan con el mismo código en minúscula (%): %. Pasa sus vehículos a uno solo y vuelve a migrar.', r.normal, r.escritos;
    END LOOP;
END $$;

-- ── P1 ─────────────────────────────────────────────────────────────────
UPDATE flota.vehiculo
   SET placa = upper(regexp_replace(placa, '[\s -]', '', 'g'))
 WHERE deleted_at IS NULL
   AND placa <> upper(regexp_replace(placa, '[\s -]', '', 'g'));

ALTER TABLE flota.vehiculo
    ADD CONSTRAINT ck_vehiculo_placa CHECK (placa ~ '^[A-Z0-9]+$') NOT VALID;

-- ── P2 ─────────────────────────────────────────────────────────────────
UPDATE flota.tipo_vehiculo SET codigo = lower(btrim(codigo)) WHERE codigo <> lower(btrim(codigo));

ALTER TABLE flota.tipo_vehiculo
    ADD CONSTRAINT ck_tipo_vehiculo_codigo CHECK (codigo = lower(btrim(codigo)) AND btrim(codigo) <> '');

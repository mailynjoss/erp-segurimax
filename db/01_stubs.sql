-- STUBS: tablas de otros dominios (inventario, clientes, ordenes, comun) que flota referencia. Solo columnas mínimas.
-- NO son el diseño real de esos dominios; existen para que las FK de flota carguen.
CREATE TABLE clientes.cliente_agencia (
    cliente_agencia_id BIGSERIAL PRIMARY KEY,
    org_id BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    nombre TEXT NOT NULL
);
CREATE TABLE inventario.producto (
    producto_id BIGSERIAL PRIMARY KEY,
    org_id BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    nombre TEXT NOT NULL
);
CREATE TABLE ordenes.orden_trabajo (
    orden_id         BIGSERIAL PRIMARY KEY,
    org_id           BIGINT NOT NULL REFERENCES registry.organizacion(org_id),
    vehiculo_id      BIGINT NOT NULL,
    tipo_servicio_id BIGINT NOT NULL,
    estado           TEXT NOT NULL DEFAULT 'abierta',
    km_apertura      INT NOT NULL DEFAULT 0,
    km_cierre        INT,
    fecha_cierre     TIMESTAMPTZ,
    mm_llanta_del    NUMERIC(4,1),
    mm_llanta_tra    NUMERIC(4,1)
);
CREATE TABLE comun.parametro (
    clave TEXT PRIMARY KEY,
    valor TEXT NOT NULL,
    tipo_dato TEXT NOT NULL,
    descripcion TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

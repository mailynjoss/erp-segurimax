package com.serlogin.api.inventario.infrastructure.jdbc;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.ConflictException;
import com.serlogin.api.flota.shared.domain.exceptions.NotFoundException;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.inventario.application.Filtros;
import com.serlogin.api.inventario.application.Vistas;
import com.serlogin.api.inventario.application.out.InventarioRepositoryPort;
import com.serlogin.api.inventario.domain.CompraManual;
import com.serlogin.api.inventario.domain.NuevoMovimiento;
import com.serlogin.api.inventario.domain.NuevoProducto;
import com.serlogin.api.shared.jdbc.ContextoJdbc;
import com.serlogin.api.shared.jdbc.ErroresBase;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.sql.Date;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.function.Supplier;

/**
 * Inventario sobre serlogin_erp con JdbcClient. Toda operación corre en una transacción que primero declara el contexto
 * (seguridad por fila). Las listas filtran además por la organización de quien llama: SERLOGIN (plataforma) podría ver
 * todas, pero su inventario es el suyo.
 */
@Component
public class InventarioJdbcAdapter implements InventarioRepositoryPort {

    private static final Map<String, String> MENSAJES = Map.ofEntries(
            Map.entry("uq_categoria_nombre", "Ya existe una categoría con ese nombre"),
            Map.entry("uq_marca_nombre", "Ya existe una marca con ese nombre"),
            Map.entry("uq_bodega_codigo", "Ya existe una bodega con ese código"),
            Map.entry("uq_bodega_principal", "La organización ya tiene una bodega principal activa"),
            Map.entry("uq_bodega_maleta_tecnico", "Ese técnico ya tiene una maleta activa"),
            Map.entry("uq_producto_codigo", "Ya existe un producto con ese código"),
            Map.entry("uq_proveedor_ruc", "Ya existe un proveedor con ese RUC"),
            Map.entry("uq_compra_numero", "Esa factura de ese proveedor ya está registrada"),
            Map.entry("uq_mov_detalle_producto", "Un producto va una sola vez por movimiento"),
            Map.entry("categoria_id_fkey", "La categoría no existe"),
            Map.entry("marca_id_fkey", "La marca no existe"),
            Map.entry("responsable_id_fkey", "El responsable no es un usuario conocido por el ERP"),
            Map.entry("producto_id_fkey", "El producto no existe"),
            Map.entry("proveedor_id_fkey", "El proveedor no existe"),
            Map.entry("bodega_origen_id_fkey", "La bodega de origen no existe"),
            Map.entry("bodega_destino_id_fkey", "La bodega de destino no existe"));

    private final JdbcClient jdbc;

    public InventarioJdbcAdapter(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    private <T> T con(Contexto c, Supplier<T> trabajo) {
        ContextoJdbc.declarar(jdbc, c);
        try {
            return trabajo.get();
        } catch (DataAccessException e) {
            throw ErroresBase.traducir(e, MENSAJES);
        }
    }

    // ── Categorías y marcas ──

    @Override
    @Transactional(readOnly = true)
    public List<Vistas.Categoria> categorias(Contexto c) {
        return con(c, () -> jdbc.sql("""
                        SELECT categoria_id, nombre, activo, excluida_de_conteo FROM inventario.categoria
                        WHERE org_id = ? ORDER BY nombre""")
                .param(c.orgId()).query(InventarioJdbcAdapter::categoria).list());
    }

    @Override
    @Transactional
    public Vistas.Categoria crearCategoria(Contexto c, String nombre, boolean excluida) {
        return con(c, () -> jdbc.sql("""
                        INSERT INTO inventario.categoria (org_id, nombre, excluida_de_conteo) VALUES (?, ?, ?)
                        RETURNING categoria_id, nombre, activo, excluida_de_conteo""")
                .param(c.orgId()).param(nombre).param(excluida).query(InventarioJdbcAdapter::categoria).single());
    }

    @Override
    @Transactional
    public Vistas.Categoria actualizarCategoria(Contexto c, long id, String nombre, Boolean activo, Boolean excluida) {
        return con(c, () -> jdbc.sql("""
                        UPDATE inventario.categoria SET nombre = coalesce(?, nombre), activo = coalesce(?, activo),
                            excluida_de_conteo = coalesce(?, excluida_de_conteo)
                        WHERE categoria_id = ? AND org_id = ?
                        RETURNING categoria_id, nombre, activo, excluida_de_conteo""")
                .param(nombre).param(activo).param(excluida).param(id).param(c.orgId())
                .query(InventarioJdbcAdapter::categoria).optional()
                .orElseThrow(() -> new NotFoundException("No existe la categoría " + id)));
    }

    private static Vistas.Categoria categoria(ResultSet rs, int n) throws SQLException {
        return new Vistas.Categoria(rs.getLong("categoria_id"), rs.getString("nombre"), rs.getBoolean("activo"),
                rs.getBoolean("excluida_de_conteo"));
    }

    @Override
    @Transactional(readOnly = true)
    public List<Vistas.Marca> marcas(Contexto c) {
        return con(c, () -> jdbc.sql("SELECT marca_id, nombre, activo FROM inventario.marca WHERE org_id = ? ORDER BY nombre")
                .param(c.orgId())
                .query((rs, n) -> new Vistas.Marca(rs.getLong("marca_id"), rs.getString("nombre"), rs.getBoolean("activo")))
                .list());
    }

    @Override
    @Transactional
    public Vistas.Marca crearMarca(Contexto c, String nombre) {
        return con(c, () -> jdbc.sql("INSERT INTO inventario.marca (org_id, nombre) VALUES (?, ?) RETURNING marca_id, nombre, activo")
                .param(c.orgId()).param(nombre)
                .query((rs, n) -> new Vistas.Marca(rs.getLong("marca_id"), rs.getString("nombre"), rs.getBoolean("activo")))
                .single());
    }

    // ── Bodegas ──

    private static final String BODEGA_SELECT = """
            SELECT b.bodega_id, b.codigo, b.nombre, b.tipo, b.responsable_id, u.nombres AS responsable, b.direccion, b.activo
            FROM inventario.bodega b LEFT JOIN registry.usuario u ON u.usuario_id = b.responsable_id
            """;

    private static Vistas.Bodega bodega(ResultSet rs, int n) throws SQLException {
        return new Vistas.Bodega(rs.getLong("bodega_id"), rs.getString("codigo"), rs.getString("nombre"),
                rs.getString("tipo"), largo(rs, "responsable_id"), rs.getString("responsable"), rs.getString("direccion"),
                rs.getBoolean("activo"));
    }

    @Override
    @Transactional(readOnly = true)
    public List<Vistas.Bodega> bodegas(Contexto c, boolean incluirInactivas) {
        return con(c, () -> jdbc.sql(BODEGA_SELECT + " WHERE b.org_id = ? AND (? OR b.activo) ORDER BY b.tipo, b.codigo")
                .param(c.orgId()).param(incluirInactivas).query(InventarioJdbcAdapter::bodega).list());
    }

    @Override
    @Transactional
    public Vistas.Bodega crearBodega(Contexto c, String codigo, String nombre, String tipo, Long responsableId,
                                     String direccion) {
        return con(c, () -> {
            long id = jdbc.sql("""
                            INSERT INTO inventario.bodega (org_id, codigo, nombre, tipo, responsable_id, direccion)
                            VALUES (?, ?, ?, ?, ?, ?) RETURNING bodega_id""")
                    .param(c.orgId()).param(codigo).param(nombre).param(tipo).param(responsableId).param(direccion)
                    .query(Long.class).single();
            return jdbc.sql(BODEGA_SELECT + " WHERE b.bodega_id = ?").param(id).query(InventarioJdbcAdapter::bodega).single();
        });
    }

    @Override
    @Transactional
    public Vistas.Bodega actualizarBodega(Contexto c, long id, String nombre, String direccion, Boolean activo) {
        return con(c, () -> {
            int n = jdbc.sql("""
                            UPDATE inventario.bodega SET nombre = coalesce(?, nombre), direccion = coalesce(?, direccion),
                                activo = coalesce(?, activo)
                            WHERE bodega_id = ? AND org_id = ?""")
                    .param(nombre).param(direccion).param(activo).param(id).param(c.orgId()).update();
            if (n == 0) {
                throw new NotFoundException("No existe la bodega " + id);
            }
            return jdbc.sql(BODEGA_SELECT + " WHERE b.bodega_id = ?").param(id).query(InventarioJdbcAdapter::bodega).single();
        });
    }

    // ── Productos ──

    private static final String PRODUCTO_SELECT = """
            SELECT p.producto_id, p.codigo, p.nombre, p.tipo, p.categoria_id, c.nombre AS categoria, p.marca_id,
                   m.nombre AS marca, p.referencia, p.unidad_medida, p.tarifa_iva, p.costo_promedio, p.precio_costo_ult,
                   p.precio_venta, p.stock_min, p.stock_max, p.activo,
                   coalesce((SELECT sum(s.cantidad) FROM inventario.stock s WHERE s.producto_id = p.producto_id), 0) AS stock_total,
                   count(*) OVER () AS total_filas
            FROM inventario.producto p
            LEFT JOIN inventario.categoria c ON c.categoria_id = p.categoria_id
            LEFT JOIN inventario.marca m ON m.marca_id = p.marca_id
            """;

    private static Vistas.Producto producto(ResultSet rs, int n) throws SQLException {
        return new Vistas.Producto(rs.getLong("producto_id"), rs.getString("codigo"), rs.getString("nombre"),
                rs.getString("tipo"), largo(rs, "categoria_id"), rs.getString("categoria"), largo(rs, "marca_id"),
                rs.getString("marca"), rs.getString("referencia"), rs.getString("unidad_medida"),
                rs.getBigDecimal("tarifa_iva"), rs.getBigDecimal("costo_promedio"), rs.getBigDecimal("precio_costo_ult"),
                rs.getBigDecimal("precio_venta"), rs.getBigDecimal("stock_min"), rs.getBigDecimal("stock_max"),
                rs.getBigDecimal("stock_total"), rs.getBoolean("activo"));
    }

    @Override
    @Transactional(readOnly = true)
    public Vistas.Pagina<Vistas.Producto> productos(Contexto c, Filtros.Productos f) {
        return con(c, () -> {
            String texto = f.texto() == null ? null : "%" + f.texto().strip() + "%";
            List<long[]> total = new ArrayList<>();
            List<Vistas.Producto> filas = jdbc.sql(PRODUCTO_SELECT + """
                             WHERE p.org_id = :org
                               AND (CAST(:texto AS text) IS NULL OR p.codigo ILIKE :texto OR p.nombre ILIKE :texto OR p.referencia ILIKE :texto)
                               AND (CAST(:cat AS bigint) IS NULL OR p.categoria_id = :cat)
                               AND (CAST(:activo AS boolean) IS NULL OR p.activo = :activo)
                               AND (NOT :bajo OR p.producto_id IN (SELECT producto_id FROM inventario.v_stock_bajo_minimo WHERE org_id = :org))
                             ORDER BY p.nombre LIMIT :lim OFFSET :off""")
                    .param("org", c.orgId()).param("texto", texto).param("cat", f.categoriaId()).param("activo", f.activo())
                    .param("bajo", f.bajoMinimo()).param("lim", f.tamano()).param("off", (long) f.pagina() * f.tamano())
                    .query((rs, n) -> {
                        if (n == 0) {
                            total.add(new long[]{rs.getLong("total_filas")});
                        }
                        return producto(rs, n);
                    }).list();
            return new Vistas.Pagina<>(filas, f.pagina(), f.tamano(), total.isEmpty() ? 0 : total.get(0)[0]);
        });
    }

    @Override
    @Transactional(readOnly = true)
    public Optional<Vistas.Producto> producto(Contexto c, long id) {
        return con(c, () -> jdbc.sql(PRODUCTO_SELECT + " WHERE p.producto_id = ? AND p.org_id = ?")
                .param(id).param(c.orgId()).query(InventarioJdbcAdapter::producto).optional());
    }

    @Override
    @Transactional
    public long crearProducto(Contexto c, NuevoProducto p) {
        return con(c, () -> jdbc.sql("""
                        INSERT INTO inventario.producto (org_id, codigo, nombre, tipo, categoria_id, marca_id, referencia,
                            unidad_medida, tarifa_iva, precio_venta, stock_min, stock_max)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING producto_id""")
                .param(c.orgId()).param(p.codigo()).param(p.nombre()).param(p.tipo()).param(p.categoriaId())
                .param(p.marcaId()).param(p.referencia()).param(p.unidadMedida()).param(p.tarifaIva())
                .param(p.precioVenta()).param(p.stockMin()).param(p.stockMax())
                .query(Long.class).single());
    }

    @Override
    @Transactional
    public void actualizarProducto(Contexto c, long id, NuevoProducto p) {
        con(c, () -> jdbc.sql("""
                        UPDATE inventario.producto SET codigo = ?, nombre = ?, tipo = ?, categoria_id = ?, marca_id = ?,
                            referencia = ?, unidad_medida = ?, tarifa_iva = ?, precio_venta = ?, stock_min = ?, stock_max = ?
                        WHERE producto_id = ? AND org_id = ?""")
                .param(p.codigo()).param(p.nombre()).param(p.tipo()).param(p.categoriaId()).param(p.marcaId())
                .param(p.referencia()).param(p.unidadMedida()).param(p.tarifaIva()).param(p.precioVenta())
                .param(p.stockMin()).param(p.stockMax()).param(id).param(c.orgId())
                .update());
    }

    @Override
    @Transactional
    public void activarProducto(Contexto c, long id, boolean activo) {
        con(c, () -> jdbc.sql("UPDATE inventario.producto SET activo = ? WHERE producto_id = ? AND org_id = ?")
                .param(activo).param(id).param(c.orgId()).update());
    }

    // ── Existencias ──

    @Override
    @Transactional(readOnly = true)
    public List<Vistas.Stock> stock(Contexto c, Long bodegaId, Long productoId, boolean soloConExistencia) {
        return con(c, () -> jdbc.sql("""
                        SELECT s.producto_id, p.codigo, p.nombre AS producto, p.unidad_medida, s.bodega_id,
                               b.nombre AS bodega, s.cantidad, p.stock_min
                        FROM inventario.stock s
                        JOIN inventario.producto p ON p.producto_id = s.producto_id
                        JOIN inventario.bodega b ON b.bodega_id = s.bodega_id
                        WHERE s.org_id = :org AND (CAST(:bod AS bigint) IS NULL OR s.bodega_id = :bod)
                          AND (CAST(:prod AS bigint) IS NULL OR s.producto_id = :prod)
                          AND (NOT :solo OR s.cantidad > 0)
                        ORDER BY b.codigo, p.nombre""")
                .param("org", c.orgId()).param("bod", bodegaId).param("prod", productoId).param("solo", soloConExistencia)
                .query((rs, n) -> new Vistas.Stock(rs.getLong("producto_id"), rs.getString("codigo"),
                        rs.getString("producto"), rs.getString("unidad_medida"), rs.getLong("bodega_id"),
                        rs.getString("bodega"), rs.getBigDecimal("cantidad"), rs.getBigDecimal("stock_min")))
                .list());
    }

    @Override
    @Transactional(readOnly = true)
    public Vistas.Pagina<Vistas.Kardex> kardex(Contexto c, Filtros.Kardex f) {
        return con(c, () -> {
            List<Long> total = new ArrayList<>();
            List<Vistas.Kardex> filas = jdbc.sql("""
                            SELECT k.kardex_id, k.creado_en, k.producto_id, p.codigo || ' ' || p.nombre AS producto,
                                   k.bodega_id, b.nombre AS bodega, k.tipo, k.signo, k.cantidad, k.costo_unitario,
                                   k.saldo_cantidad, k.saldo_valor, k.movimiento_id, k.documento, count(*) OVER () AS total_filas
                            FROM inventario.kardex k
                            JOIN inventario.producto p ON p.producto_id = k.producto_id
                            JOIN inventario.bodega b ON b.bodega_id = k.bodega_id
                            WHERE k.org_id = :org AND (CAST(:prod AS bigint) IS NULL OR k.producto_id = :prod)
                              AND (CAST(:bod AS bigint) IS NULL OR k.bodega_id = :bod)
                              AND (CAST(:desde AS date) IS NULL OR k.creado_en >= CAST(:desde AS date))
                              AND (CAST(:hasta AS date) IS NULL OR k.creado_en < CAST(:hasta AS date) + 1)
                            ORDER BY k.kardex_id DESC LIMIT :lim OFFSET :off""")
                    .param("org", c.orgId()).param("prod", f.productoId()).param("bod", f.bodegaId())
                    .param("desde", fecha(f.desde())).param("hasta", fecha(f.hasta()))
                    .param("lim", f.tamano()).param("off", (long) f.pagina() * f.tamano())
                    .query((rs, n) -> {
                        if (n == 0) {
                            total.add(rs.getLong("total_filas"));
                        }
                        return new Vistas.Kardex(rs.getLong("kardex_id"), instante(rs, "creado_en"),
                                rs.getLong("producto_id"), rs.getString("producto"), rs.getLong("bodega_id"),
                                rs.getString("bodega"), rs.getString("tipo"), rs.getInt("signo"),
                                rs.getBigDecimal("cantidad"), rs.getBigDecimal("costo_unitario"),
                                rs.getBigDecimal("saldo_cantidad"), rs.getBigDecimal("saldo_valor"),
                                rs.getLong("movimiento_id"), rs.getString("documento"));
                    }).list();
            return new Vistas.Pagina<>(filas, f.pagina(), f.tamano(), total.isEmpty() ? 0 : total.get(0));
        });
    }

    // ── Proveedores ──

    private static Vistas.Proveedor proveedor(ResultSet rs, int n) throws SQLException {
        return new Vistas.Proveedor(rs.getLong("proveedor_id"), rs.getString("ruc"), rs.getString("nombre"),
                rs.getString("nombre_comercial"), rs.getString("telefono"), rs.getString("email"), rs.getBoolean("activo"));
    }

    private static final String PROVEEDOR_COLUMNAS = "proveedor_id, ruc, nombre, nombre_comercial, telefono, email, activo";

    @Override
    @Transactional(readOnly = true)
    public List<Vistas.Proveedor> proveedores(Contexto c, String texto) {
        return con(c, () -> jdbc.sql("SELECT " + PROVEEDOR_COLUMNAS + """
                         FROM inventario.proveedor WHERE org_id = :org
                          AND (CAST(:t AS text) IS NULL OR ruc LIKE :t OR nombre ILIKE :t OR nombre_comercial ILIKE :t)
                        ORDER BY nombre""")
                .param("org", c.orgId()).param("t", texto == null ? null : "%" + texto + "%")
                .query(InventarioJdbcAdapter::proveedor).list());
    }

    @Override
    @Transactional
    public Vistas.Proveedor crearProveedor(Contexto c, String ruc, String nombre, String nombreComercial, String telefono,
                                           String email) {
        return con(c, () -> jdbc.sql("""
                        INSERT INTO inventario.proveedor (org_id, ruc, nombre, nombre_comercial, telefono, email)
                        VALUES (?, ?, ?, ?, ?, ?::citext) RETURNING """ + PROVEEDOR_COLUMNAS)
                .param(c.orgId()).param(ruc).param(nombre).param(nombreComercial).param(telefono).param(email)
                .query(InventarioJdbcAdapter::proveedor).single());
    }

    @Override
    @Transactional
    public Vistas.Proveedor actualizarProveedor(Contexto c, long id, String nombre, String nombreComercial,
                                                String telefono, String email, Boolean activo) {
        return con(c, () -> jdbc.sql("""
                        UPDATE inventario.proveedor SET nombre = coalesce(?, nombre),
                            nombre_comercial = coalesce(?, nombre_comercial), telefono = coalesce(?, telefono),
                            email = coalesce(?::citext, email), activo = coalesce(?, activo)
                        WHERE proveedor_id = ? AND org_id = ? RETURNING """ + PROVEEDOR_COLUMNAS)
                .param(nombre).param(nombreComercial).param(telefono).param(email).param(activo).param(id).param(c.orgId())
                .query(InventarioJdbcAdapter::proveedor).optional()
                .orElseThrow(() -> new NotFoundException("No existe el proveedor " + id)));
    }

    // ── Compras ──

    private static final String COMPRA_SELECT = """
            SELECT c.compra_id, c.proveedor_id, pr.nombre AS proveedor, c.origen, c.numero_factura, c.fecha, c.subtotal,
                   c.descuento, c.iva, c.total, c.estado, count(*) OVER () AS total_filas
            FROM inventario.compra c JOIN inventario.proveedor pr ON pr.proveedor_id = c.proveedor_id
            """;

    private Vistas.Compra compraSinLineas(ResultSet rs) throws SQLException {
        return new Vistas.Compra(rs.getLong("compra_id"), rs.getLong("proveedor_id"), rs.getString("proveedor"),
                rs.getString("origen"), rs.getString("numero_factura"), rs.getObject("fecha", LocalDate.class),
                rs.getBigDecimal("subtotal"), rs.getBigDecimal("descuento"), rs.getBigDecimal("iva"),
                rs.getBigDecimal("total"), rs.getString("estado"), List.of());
    }

    @Override
    @Transactional(readOnly = true)
    public Vistas.Pagina<Vistas.Compra> compras(Contexto c, Filtros.Compras f) {
        return con(c, () -> {
            List<Long> total = new ArrayList<>();
            List<Vistas.Compra> filas = jdbc.sql(COMPRA_SELECT + """
                             WHERE c.org_id = :org AND (CAST(:prov AS bigint) IS NULL OR c.proveedor_id = :prov)
                               AND (CAST(:estado AS text) IS NULL OR c.estado = :estado)
                               AND (CAST(:desde AS date) IS NULL OR c.fecha >= CAST(:desde AS date))
                               AND (CAST(:hasta AS date) IS NULL OR c.fecha <= CAST(:hasta AS date))
                               AND (CAST(:t AS text) IS NULL OR c.numero_factura ILIKE :t OR pr.nombre ILIKE :t)
                             ORDER BY c.fecha DESC, c.compra_id DESC LIMIT :lim OFFSET :off""")
                    .param("org", c.orgId()).param("prov", f.proveedorId()).param("estado", f.estado())
                    .param("desde", fecha(f.desde())).param("hasta", fecha(f.hasta()))
                    .param("t", f.texto() == null ? null : "%" + f.texto().strip() + "%")
                    .param("lim", f.tamano()).param("off", (long) f.pagina() * f.tamano())
                    .query((rs, n) -> {
                        if (n == 0) {
                            total.add(rs.getLong("total_filas"));
                        }
                        return compraSinLineas(rs);
                    }).list();
            return new Vistas.Pagina<>(filas, f.pagina(), f.tamano(), total.isEmpty() ? 0 : total.get(0));
        });
    }

    @Override
    @Transactional(readOnly = true)
    public Optional<Vistas.Compra> compra(Contexto c, long id) {
        return con(c, () -> leerCompra(c, id));
    }

    private Optional<Vistas.Compra> leerCompra(Contexto c, long id) {
        Optional<Vistas.Compra> cabecera = jdbc.sql(COMPRA_SELECT + " WHERE c.compra_id = ? AND c.org_id = ?")
                .param(id).param(c.orgId()).query((rs, n) -> compraSinLineas(rs)).optional();
        return cabecera.map(cab -> {
            List<Vistas.LineaCompra> lineas = jdbc.sql("""
                            SELECT d.detalle_id, d.producto_id, p.codigo || ' ' || p.nombre AS producto, d.codigo_proveedor,
                                   d.descripcion_proveedor, d.cantidad, d.precio_unitario, d.descuento, d.total_sin_impuesto,
                                   d.tarifa_iva, d.valor_iva, d.factor_conversion, d.cantidad_base, d.costo_unitario_base,
                                   d.cantidad_base - coalesce((SELECT sum(md.cantidad) FROM inventario.movimiento_detalle md
                                        JOIN inventario.movimiento m ON m.movimiento_id = md.movimiento_id
                                       WHERE md.compra_detalle_id = d.detalle_id AND m.estado = 'confirmado'), 0) AS pendiente
                            FROM inventario.compra_detalle d LEFT JOIN inventario.producto p ON p.producto_id = d.producto_id
                            WHERE d.compra_id = ? ORDER BY d.detalle_id""")
                    .param(id)
                    .query((rs, n) -> new Vistas.LineaCompra(rs.getLong("detalle_id"), largo(rs, "producto_id"),
                            rs.getString("producto"), rs.getString("codigo_proveedor"),
                            rs.getString("descripcion_proveedor"), rs.getBigDecimal("cantidad"),
                            rs.getBigDecimal("precio_unitario"), rs.getBigDecimal("descuento"),
                            rs.getBigDecimal("total_sin_impuesto"), rs.getBigDecimal("tarifa_iva"),
                            rs.getBigDecimal("valor_iva"), rs.getBigDecimal("factor_conversion"),
                            rs.getBigDecimal("cantidad_base"), rs.getBigDecimal("costo_unitario_base"),
                            rs.getBigDecimal("pendiente")))
                    .list();
            return new Vistas.Compra(cab.id(), cab.proveedorId(), cab.proveedor(), cab.origen(), cab.numeroFactura(),
                    cab.fecha(), cab.subtotal(), cab.descuento(), cab.iva(), cab.total(), cab.estado(), lineas);
        });
    }

    @Override
    @Transactional
    public long crearCompra(Contexto c, CompraManual compra) {
        return con(c, () -> {
            long id = jdbc.sql("""
                            INSERT INTO inventario.compra (org_id, proveedor_id, origen, numero_factura, fecha, subtotal,
                                descuento, iva, total, registrado_por)
                            VALUES (?, ?, 'manual', ?, ?, ?, ?, ?, ?, ?) RETURNING compra_id""")
                    .param(c.orgId()).param(compra.proveedorId()).param(compra.numeroFactura())
                    .param(Date.valueOf(compra.fecha())).param(compra.subtotal()).param(compra.descuento())
                    .param(compra.iva()).param(compra.total()).param(c.usuarioId())
                    .query(Long.class).single();
            for (CompraManual.Linea l : compra.lineas()) {
                // Si la línea no dice el producto pero el proveedor ya lo factura con ese código, se usa la equivalencia.
                Long productoId = l.productoId();
                BigDecimal factor = l.factorConversion();
                if (productoId == null && l.codigoProveedor() != null) {
                    Optional<Object[]> eq = jdbc.sql("""
                                    SELECT producto_id, factor_conversion FROM inventario.proveedor_producto
                                    WHERE proveedor_id = ? AND codigo_proveedor = ? AND activo""")
                            .param(compra.proveedorId()).param(l.codigoProveedor())
                            .query((rs, n) -> new Object[]{rs.getLong(1), rs.getBigDecimal(2)}).optional();
                    if (eq.isPresent()) {
                        productoId = (Long) eq.get()[0];
                        factor = (BigDecimal) eq.get()[1];
                    }
                }
                jdbc.sql("""
                                INSERT INTO inventario.compra_detalle (compra_id, producto_id, codigo_proveedor,
                                    descripcion_proveedor, cantidad, precio_unitario, descuento, total_sin_impuesto,
                                    tarifa_iva, valor_iva, factor_conversion)
                                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)""")
                        .param(id).param(productoId).param(l.codigoProveedor()).param(l.descripcion()).param(l.cantidad())
                        .param(l.precioUnitario()).param(l.descuento()).param(l.totalSinImpuesto()).param(l.tarifaIva())
                        .param(l.valorIva()).param(factor)
                        .update();
            }
            return id;
        });
    }

    @Override
    @Transactional
    public void asignarProductoALinea(Contexto c, long compraId, long lineaId, long productoId,
                                      BigDecimal factorConversion, boolean recordar) {
        con(c, () -> {
            Optional<Object[]> linea = jdbc.sql("""
                            SELECT d.codigo_proveedor, d.descripcion_proveedor, c.proveedor_id
                            FROM inventario.compra_detalle d JOIN inventario.compra c ON c.compra_id = d.compra_id
                            WHERE d.detalle_id = ? AND d.compra_id = ? AND c.org_id = ?""")
                    .param(lineaId).param(compraId).param(c.orgId())
                    .query((rs, n) -> new Object[]{rs.getString(1), rs.getString(2), rs.getLong(3)}).optional();
            if (linea.isEmpty()) {
                throw new NotFoundException("La compra " + compraId + " no tiene la línea " + lineaId);
            }
            jdbc.sql("""
                            UPDATE inventario.compra_detalle SET producto_id = ?, factor_conversion = coalesce(?, factor_conversion)
                            WHERE detalle_id = ?""")
                    .param(productoId).param(factorConversion).param(lineaId).update();
            String codigoProveedor = (String) linea.get()[0];
            if (recordar && codigoProveedor != null) {
                jdbc.sql("""
                                INSERT INTO inventario.proveedor_producto (org_id, proveedor_id, codigo_proveedor,
                                    descripcion_proveedor, producto_id, factor_conversion)
                                VALUES (?, ?, ?, ?, ?, coalesce(?, 1))
                                ON CONFLICT (proveedor_id, codigo_proveedor) DO UPDATE SET producto_id = EXCLUDED.producto_id,
                                    factor_conversion = EXCLUDED.factor_conversion, activo = TRUE""")
                        .param(c.orgId()).param(linea.get()[2]).param(codigoProveedor).param(linea.get()[1])
                        .param(productoId).param(factorConversion).update();
            }
            return null;
        });
    }

    @Override
    @Transactional
    public void anularCompra(Contexto c, long compraId) {
        con(c, () -> jdbc.sql("UPDATE inventario.compra SET estado = 'anulada' WHERE compra_id = ? AND org_id = ?")
                .param(compraId).param(c.orgId()).update());
    }

    @Override
    @Transactional
    public long ingresarCompra(Contexto c, long compraId, long bodegaId, List<IngresoLinea> lineas, String observacion) {
        return con(c, () -> {
            Vistas.Compra compra = leerCompra(c, compraId)
                    .orElseThrow(() -> new NotFoundException("No existe la compra " + compraId));
            if (!"pendiente".equals(compra.estado())) {
                throw new ConflictException("La compra " + compra.numeroFactura() + " está " + compra.estado()
                        + ": no admite más ingresos");
            }
            List<long[]> aIngresar = new ArrayList<>();
            List<BigDecimal> cantidades = new ArrayList<>();
            for (Vistas.LineaCompra l : compra.lineas()) {
                BigDecimal cantidad = l.pendienteIngreso();
                if (!lineas.isEmpty()) {
                    cantidad = lineas.stream().filter(x -> x.compraDetalleId() == l.id()).map(IngresoLinea::cantidad)
                            .findFirst().orElse(null);
                }
                if (cantidad != null && cantidad.signum() > 0) {
                    if (l.productoId() == null) {
                        throw new ValidationException("La línea \"" + l.descripcion() + "\" no tiene producto asignado");
                    }
                    aIngresar.add(new long[]{l.id(), l.productoId()});
                    cantidades.add(cantidad);
                }
            }
            for (IngresoLinea pedida : lineas) {
                if (compra.lineas().stream().noneMatch(l -> l.id() == pedida.compraDetalleId())) {
                    throw new ValidationException("La línea " + pedida.compraDetalleId() + " no es de esta compra");
                }
            }
            if (aIngresar.isEmpty()) {
                throw new ConflictException("No queda nada por ingresar de la compra " + compra.numeroFactura());
            }
            long mov = jdbc.sql("""
                            INSERT INTO inventario.movimiento (org_id, tipo, numero, bodega_destino_id, compra_id,
                                observacion, creado_por)
                            VALUES (?, 'ingreso', '', ?, ?, ?, ?) RETURNING movimiento_id""")
                    .param(c.orgId()).param(bodegaId).param(compraId)
                    .param(observacion == null ? "Ingreso de la factura " + compra.numeroFactura() : observacion)
                    .param(c.usuarioId()).query(Long.class).single();
            for (int i = 0; i < aIngresar.size(); i++) {
                jdbc.sql("""
                                INSERT INTO inventario.movimiento_detalle (movimiento_id, producto_id, cantidad, compra_detalle_id)
                                VALUES (?, ?, ?, ?)""")
                        .param(mov).param(aIngresar.get(i)[1]).param(cantidades.get(i)).param(aIngresar.get(i)[0])
                        .update();
            }
            jdbc.sql("UPDATE inventario.movimiento SET estado = 'confirmado', confirmado_por = ? WHERE movimiento_id = ?")
                    .param(c.usuarioId()).param(mov).update();
            return mov;
        });
    }

    // ── Movimientos ──

    private static final String MOVIMIENTO_SELECT = """
            SELECT m.movimiento_id, m.tipo, m.numero, m.fecha, m.estado, m.bodega_origen_id, bo.nombre AS bodega_origen,
                   m.bodega_destino_id, bd.nombre AS bodega_destino, m.compra_id, m.orden_id, m.observacion, m.concepto,
                   m.creado_por, m.confirmado_en, m.recibido_por, m.recibido_en, count(*) OVER () AS total_filas
            FROM inventario.movimiento m
            LEFT JOIN inventario.bodega bo ON bo.bodega_id = m.bodega_origen_id
            LEFT JOIN inventario.bodega bd ON bd.bodega_id = m.bodega_destino_id
            """;

    private static Vistas.Movimiento movimientoSinLineas(ResultSet rs) throws SQLException {
        return new Vistas.Movimiento(rs.getLong("movimiento_id"), rs.getString("tipo"), rs.getString("numero"),
                rs.getObject("fecha", LocalDate.class), rs.getString("estado"), largo(rs, "bodega_origen_id"),
                rs.getString("bodega_origen"), largo(rs, "bodega_destino_id"), rs.getString("bodega_destino"),
                largo(rs, "compra_id"), largo(rs, "orden_id"), rs.getString("observacion"), rs.getString("concepto"),
                largo(rs, "creado_por"), instante(rs, "confirmado_en"), largo(rs, "recibido_por"),
                instante(rs, "recibido_en"), List.of());
    }

    @Override
    @Transactional(readOnly = true)
    public Vistas.Pagina<Vistas.Movimiento> movimientos(Contexto c, Filtros.Movimientos f) {
        return con(c, () -> {
            List<Long> total = new ArrayList<>();
            List<Vistas.Movimiento> filas = jdbc.sql(MOVIMIENTO_SELECT + """
                             WHERE m.org_id = :org AND (CAST(:tipo AS text) IS NULL OR m.tipo = :tipo)
                               AND (CAST(:estado AS text) IS NULL OR m.estado = :estado)
                               AND (CAST(:bod AS bigint) IS NULL OR m.bodega_origen_id = :bod OR m.bodega_destino_id = :bod)
                               AND (CAST(:desde AS date) IS NULL OR m.fecha >= CAST(:desde AS date))
                               AND (CAST(:hasta AS date) IS NULL OR m.fecha <= CAST(:hasta AS date))
                             ORDER BY m.movimiento_id DESC LIMIT :lim OFFSET :off""")
                    .param("org", c.orgId()).param("tipo", f.tipo()).param("estado", f.estado()).param("bod", f.bodegaId())
                    .param("desde", fecha(f.desde())).param("hasta", fecha(f.hasta()))
                    .param("lim", f.tamano()).param("off", (long) f.pagina() * f.tamano())
                    .query((rs, n) -> {
                        if (n == 0) {
                            total.add(rs.getLong("total_filas"));
                        }
                        return movimientoSinLineas(rs);
                    }).list();
            return new Vistas.Pagina<>(filas, f.pagina(), f.tamano(), total.isEmpty() ? 0 : total.get(0));
        });
    }

    @Override
    @Transactional(readOnly = true)
    public Optional<Vistas.Movimiento> movimiento(Contexto c, long id) {
        return con(c, () -> jdbc.sql(MOVIMIENTO_SELECT + " WHERE m.movimiento_id = ? AND m.org_id = ?")
                .param(id).param(c.orgId()).query((rs, n) -> movimientoSinLineas(rs)).optional()
                .map(m -> {
                    List<Vistas.LineaMovimiento> lineas = jdbc.sql("""
                                    SELECT d.detalle_id, d.producto_id, p.codigo, p.nombre, d.cantidad, d.costo_unitario,
                                           d.compra_detalle_id, d.precio_venta, d.observacion
                                    FROM inventario.movimiento_detalle d JOIN inventario.producto p ON p.producto_id = d.producto_id
                                    WHERE d.movimiento_id = ? ORDER BY d.detalle_id""")
                            .param(id)
                            .query((rs, n) -> new Vistas.LineaMovimiento(rs.getLong("detalle_id"), rs.getLong("producto_id"),
                                    rs.getString("codigo"), rs.getString("nombre"), rs.getBigDecimal("cantidad"),
                                    rs.getBigDecimal("costo_unitario"), largo(rs, "compra_detalle_id"),
                                    rs.getBigDecimal("precio_venta"), rs.getString("observacion")))
                            .list();
                    return new Vistas.Movimiento(m.id(), m.tipo(), m.numero(), m.fecha(), m.estado(), m.bodegaOrigenId(),
                            m.bodegaOrigen(), m.bodegaDestinoId(), m.bodegaDestino(), m.compraId(), m.ordenId(),
                            m.observacion(), m.concepto(), m.creadoPor(), m.confirmadoEn(), m.recibidoPor(),
                            m.recibidoEn(), lineas);
                }));
    }

    @Override
    @Transactional
    public long crearMovimiento(Contexto c, NuevoMovimiento m, boolean confirmar) {
        return con(c, () -> {
            long id = jdbc.sql("""
                            INSERT INTO inventario.movimiento (org_id, tipo, numero, fecha, bodega_origen_id, bodega_destino_id,
                                observacion, concepto, creado_por)
                            VALUES (?, ?, '', ?, ?, ?, ?, ?, ?) RETURNING movimiento_id""")
                    .param(c.orgId()).param(m.tipo()).param(Date.valueOf(m.fecha())).param(m.bodegaOrigenId())
                    .param(m.bodegaDestinoId()).param(m.observacion()).param(m.concepto()).param(c.usuarioId())
                    .query(Long.class).single();
            for (NuevoMovimiento.Linea l : m.lineas()) {
                jdbc.sql("""
                                INSERT INTO inventario.movimiento_detalle (movimiento_id, producto_id, cantidad, costo_unitario,
                                    precio_venta, observacion)
                                VALUES (?, ?, ?, ?, ?, ?)""")
                        .param(id).param(l.productoId()).param(l.cantidad()).param(l.costoUnitario())
                        .param(l.precioVenta()).param(l.observacion()).update();
            }
            if (confirmar) {
                jdbc.sql("UPDATE inventario.movimiento SET estado = 'confirmado', confirmado_por = ? WHERE movimiento_id = ?")
                        .param(c.usuarioId()).param(id).update();
            }
            return id;
        });
    }

    @Override
    @Transactional
    public void confirmarMovimiento(Contexto c, long id) {
        cambiarEstado(c, id, "borrador", "confirmado",
                "Solo un movimiento en borrador se confirma");
    }

    @Override
    @Transactional
    public void recibirMovimiento(Contexto c, long id) {
        // Solo cambia el estado: la base anota quién y cuándo recibió, y comprueba que sea el dueño de la maleta.
        con(c, () -> {
            int n = jdbc.sql("""
                            UPDATE inventario.movimiento SET estado = 'confirmado'
                            WHERE movimiento_id = ? AND org_id = ? AND estado = 'por_confirmar'""")
                    .param(id).param(c.orgId()).update();
            if (n == 0) {
                throw new ConflictException("Solo una transferencia a una maleta, pendiente de recibir, se recibe");
            }
            return n;
        });
    }

    @Override
    @Transactional
    public void anularMovimiento(Contexto c, long id) {
        con(c, () -> {
            int n = jdbc.sql("""
                            UPDATE inventario.movimiento SET estado = 'anulado'
                            WHERE movimiento_id = ? AND org_id = ? AND estado <> 'anulado'""")
                    .param(id).param(c.orgId()).update();
            if (n == 0) {
                throw new ConflictException("El movimiento ya está anulado");
            }
            return n;
        });
    }

    @Override
    @Transactional
    public void borrarBorrador(Contexto c, long id) {
        con(c, () -> {
            int n = jdbc.sql("DELETE FROM inventario.movimiento WHERE movimiento_id = ? AND org_id = ? AND estado = 'borrador'")
                    .param(id).param(c.orgId()).update();
            if (n == 0) {
                throw new ConflictException("Solo se borra un movimiento en borrador; uno confirmado se anula");
            }
            return n;
        });
    }

    private void cambiarEstado(Contexto c, long id, String desde, String hacia, String siNoEsta) {
        con(c, () -> {
            int n = jdbc.sql("""
                            UPDATE inventario.movimiento SET estado = ?, confirmado_por = coalesce(confirmado_por, ?)
                            WHERE movimiento_id = ? AND org_id = ? AND estado = ?""")
                    .param(hacia).param(c.usuarioId()).param(id).param(c.orgId()).param(desde).update();
            if (n == 0) {
                throw new ConflictException(siNoEsta);
            }
            return n;
        });
    }

    // ── Conversión ──

    private static Long largo(ResultSet rs, String columna) throws SQLException {
        long v = rs.getLong(columna);
        return rs.wasNull() ? null : v;
    }

    private static Instant instante(ResultSet rs, String columna) throws SQLException {
        Timestamp t = rs.getTimestamp(columna);
        return t == null ? null : t.toInstant();
    }

    private static Date fecha(LocalDate f) {
        return f == null ? null : Date.valueOf(f);
    }
}

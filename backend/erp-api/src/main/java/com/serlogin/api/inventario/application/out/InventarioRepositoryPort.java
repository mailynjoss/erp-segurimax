package com.serlogin.api.inventario.application.out;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.inventario.application.Filtros;
import com.serlogin.api.inventario.application.Vistas;
import com.serlogin.api.inventario.domain.CompraManual;
import com.serlogin.api.inventario.domain.NuevoMovimiento;
import com.serlogin.api.inventario.domain.NuevoProducto;

import java.math.BigDecimal;
import java.util.List;
import java.util.Optional;

/**
 * Persistencia del inventario. Cada operación es una transacción que declara primero el contexto (seguridad por
 * fila). El kárdex y el stock nunca se escriben aquí: se confirma un movimiento y la base los escribe.
 */
public interface InventarioRepositoryPort {

    // Catálogos
    List<Vistas.Categoria> categorias(Contexto c);

    Vistas.Categoria crearCategoria(Contexto c, String nombre, boolean excluidaDeConteo);

    Vistas.Categoria actualizarCategoria(Contexto c, long id, String nombre, Boolean activo, Boolean excluidaDeConteo);

    List<Vistas.Marca> marcas(Contexto c);

    Vistas.Marca crearMarca(Contexto c, String nombre);

    List<Vistas.Bodega> bodegas(Contexto c, boolean incluirInactivas);

    Vistas.Bodega crearBodega(Contexto c, String codigo, String nombre, String tipo, Long responsableId, String direccion);

    Vistas.Bodega actualizarBodega(Contexto c, long id, String nombre, String direccion, Boolean activo);

    // Productos
    Vistas.Pagina<Vistas.Producto> productos(Contexto c, Filtros.Productos f);

    Optional<Vistas.Producto> producto(Contexto c, long id);

    long crearProducto(Contexto c, NuevoProducto p);

    void actualizarProducto(Contexto c, long id, NuevoProducto p);

    void activarProducto(Contexto c, long id, boolean activo);

    // Existencias
    List<Vistas.Stock> stock(Contexto c, Long bodegaId, Long productoId, boolean soloConExistencia);

    Vistas.Pagina<Vistas.Kardex> kardex(Contexto c, Filtros.Kardex f);

    // Proveedores
    List<Vistas.Proveedor> proveedores(Contexto c, String texto);

    Vistas.Proveedor crearProveedor(Contexto c, String ruc, String nombre, String nombreComercial, String telefono,
                                    String email);

    Vistas.Proveedor actualizarProveedor(Contexto c, long id, String nombre, String nombreComercial, String telefono,
                                         String email, Boolean activo);

    // Compras
    Vistas.Pagina<Vistas.Compra> compras(Contexto c, Filtros.Compras f);

    Optional<Vistas.Compra> compra(Contexto c, long id);

    long crearCompra(Contexto c, CompraManual compra);

    /** Asigna (o cambia) el producto de una línea; con recordar=true queda la equivalencia código del proveedor → producto. */
    void asignarProductoALinea(Contexto c, long compraId, long lineaId, long productoId, BigDecimal factorConversion,
                               boolean recordar);

    void anularCompra(Contexto c, long compraId);

    /**
     * Crea y confirma el ingreso a bodega de una compra. lineas vacío = todo lo pendiente; si no, la cantidad de cada
     * línea de factura que se recibe ahora. Devuelve el id del movimiento.
     */
    long ingresarCompra(Contexto c, long compraId, long bodegaId, List<IngresoLinea> lineas, String observacion);

    record IngresoLinea(long compraDetalleId, BigDecimal cantidad) {
    }

    // Movimientos
    Vistas.Pagina<Vistas.Movimiento> movimientos(Contexto c, Filtros.Movimientos f);

    Optional<Vistas.Movimiento> movimiento(Contexto c, long id);

    /** Crea el movimiento en borrador; con confirmar=true lo confirma en la misma transacción (si falla, no queda nada). */
    long crearMovimiento(Contexto c, NuevoMovimiento m, boolean confirmar);

    void confirmarMovimiento(Contexto c, long id);

    void recibirMovimiento(Contexto c, long id);

    void anularMovimiento(Contexto c, long id);

    void borrarBorrador(Contexto c, long id);
}

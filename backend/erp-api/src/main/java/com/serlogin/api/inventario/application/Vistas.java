package com.serlogin.api.inventario.application;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

/** Lo que el inventario devuelve a la web y a la app: lecturas armadas por la base (tablas y vistas). */
public final class Vistas {

    private Vistas() {
    }

    public record Categoria(long id, String nombre, boolean activo, boolean excluidaDeConteo) {
    }

    public record Marca(long id, String nombre, boolean activo) {
    }

    public record Bodega(long id, String codigo, String nombre, String tipo, Long responsableId, String responsable,
                         String direccion, boolean activo) {
    }

    public record Producto(long id, String codigo, String nombre, String tipo, Long categoriaId, String categoria,
                           Long marcaId, String marca, String referencia, String unidadMedida, BigDecimal tarifaIva,
                           BigDecimal costoPromedio, BigDecimal precioCostoUltimo, BigDecimal precioVenta,
                           BigDecimal stockMin, BigDecimal stockMax, BigDecimal stockTotal, boolean activo) {
    }

    public record Stock(long productoId, String codigo, String producto, String unidadMedida, long bodegaId,
                        String bodega, BigDecimal cantidad, BigDecimal stockMin) {
    }

    public record Kardex(long id, Instant fecha, long productoId, String producto, long bodegaId, String bodega,
                         String tipo, int signo, BigDecimal cantidad, BigDecimal costoUnitario, BigDecimal saldoCantidad,
                         BigDecimal saldoValor, long movimientoId, String documento) {
    }

    public record Proveedor(long id, String ruc, String nombre, String nombreComercial, String telefono, String email,
                            boolean activo) {
    }

    public record Compra(long id, long proveedorId, String proveedor, String origen, String numeroFactura,
                         LocalDate fecha, BigDecimal subtotal, BigDecimal descuento, BigDecimal iva, BigDecimal total,
                         String estado, List<LineaCompra> lineas) {
    }

    public record LineaCompra(long id, Long productoId, String producto, String codigoProveedor, String descripcion,
                              BigDecimal cantidad, BigDecimal precioUnitario, BigDecimal descuento,
                              BigDecimal totalSinImpuesto, BigDecimal tarifaIva, BigDecimal valorIva,
                              BigDecimal factorConversion, BigDecimal cantidadBase, BigDecimal costoUnitarioBase,
                              BigDecimal pendienteIngreso) {
    }

    public record Movimiento(long id, String tipo, String numero, LocalDate fecha, String estado, Long bodegaOrigenId,
                             String bodegaOrigen, Long bodegaDestinoId, String bodegaDestino, Long compraId,
                             Long ordenId, String observacion, String concepto, Long creadoPor, Instant confirmadoEn,
                             Long recibidoPor, Instant recibidoEn, List<LineaMovimiento> lineas) {
    }

    public record LineaMovimiento(long id, long productoId, String codigo, String producto, BigDecimal cantidad,
                                  BigDecimal costoUnitario, Long compraDetalleId, BigDecimal precioVenta,
                                  String observacion) {
    }

    public record Pagina<T>(List<T> elementos, int pagina, int tamano, long total) {
    }
}

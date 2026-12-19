package com.serlogin.api.inventario.infrastructure.web;

import com.serlogin.api.acceso.infrastructure.web.ContextoTokenResolver;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.inventario.application.Filtros;
import com.serlogin.api.inventario.application.InventarioService;
import com.serlogin.api.inventario.application.Vistas;
import com.serlogin.api.inventario.application.out.InventarioRepositoryPort.IngresoLinea;
import com.serlogin.api.inventario.domain.CompraManual;
import com.serlogin.api.inventario.domain.NuevoMovimiento;
import com.serlogin.api.inventario.domain.NuevoProducto;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

/** API de inventario y compras. Los permisos por ruta están en ReglasDePermiso. */
@RestController
@RequestMapping("/api/inventario")
public class InventarioController {

    private final InventarioService inventario;

    public InventarioController(InventarioService inventario) {
        this.inventario = inventario;
    }

    private static Contexto ctx(HttpServletRequest r) {
        return ContextoTokenResolver.contexto(r);
    }

    // ── Categorías y marcas ──

    public record CategoriaRequest(String nombre, Boolean activo, Boolean excluidaDeConteo) {
    }

    @GetMapping("/categorias")
    public List<Vistas.Categoria> categorias(HttpServletRequest r) {
        return inventario.categorias(ctx(r));
    }

    @PostMapping("/categorias")
    @ResponseStatus(HttpStatus.CREATED)
    public Vistas.Categoria crearCategoria(@RequestBody CategoriaRequest b, HttpServletRequest r) {
        return inventario.crearCategoria(ctx(r), b.nombre(), b.excluidaDeConteo());
    }

    @PatchMapping("/categorias/{id}")
    public Vistas.Categoria actualizarCategoria(@PathVariable long id, @RequestBody CategoriaRequest b, HttpServletRequest r) {
        return inventario.actualizarCategoria(ctx(r), id, b.nombre(), b.activo(), b.excluidaDeConteo());
    }

    public record MarcaRequest(String nombre) {
    }

    @GetMapping("/marcas")
    public List<Vistas.Marca> marcas(HttpServletRequest r) {
        return inventario.marcas(ctx(r));
    }

    @PostMapping("/marcas")
    @ResponseStatus(HttpStatus.CREATED)
    public Vistas.Marca crearMarca(@RequestBody MarcaRequest b, HttpServletRequest r) {
        return inventario.crearMarca(ctx(r), b.nombre());
    }

    // ── Bodegas ──

    public record BodegaRequest(String codigo, String nombre, String tipo, Long responsableId, String direccion,
                                Boolean activo) {
    }

    @GetMapping("/bodegas")
    public List<Vistas.Bodega> bodegas(@RequestParam(defaultValue = "false") boolean incluirInactivas, HttpServletRequest r) {
        return inventario.bodegas(ctx(r), incluirInactivas);
    }

    @PostMapping("/bodegas")
    @ResponseStatus(HttpStatus.CREATED)
    public Vistas.Bodega crearBodega(@RequestBody BodegaRequest b, HttpServletRequest r) {
        return inventario.crearBodega(ctx(r), b.codigo(), b.nombre(), b.tipo(), b.responsableId(), b.direccion());
    }

    @PatchMapping("/bodegas/{id}")
    public Vistas.Bodega actualizarBodega(@PathVariable long id, @RequestBody BodegaRequest b, HttpServletRequest r) {
        return inventario.actualizarBodega(ctx(r), id, b.nombre(), b.direccion(), b.activo());
    }

    // ── Productos ──

    public record ProductoRequest(String codigo, String nombre, String tipo, Long categoriaId, Long marcaId,
                                  String referencia, String unidadMedida, BigDecimal tarifaIva, BigDecimal precioVenta,
                                  BigDecimal stockMin, BigDecimal stockMax) {
        NuevoProducto aDominio() {
            return new NuevoProducto(codigo, nombre, tipo, categoriaId, marcaId, referencia, unidadMedida, tarifaIva,
                    precioVenta, stockMin, stockMax);
        }
    }

    @GetMapping("/productos")
    public Vistas.Pagina<Vistas.Producto> productos(@RequestParam(required = false) String q,
                                                    @RequestParam(required = false) Long categoriaId,
                                                    @RequestParam(required = false) Boolean activo,
                                                    @RequestParam(defaultValue = "false") boolean bajoMinimo,
                                                    @RequestParam(required = false) Integer pagina,
                                                    @RequestParam(required = false) Integer tamano,
                                                    HttpServletRequest r) {
        return inventario.productos(ctx(r), new Filtros.Productos(q, categoriaId, activo, bajoMinimo,
                Filtros.pagina(pagina), Filtros.tamano(tamano)));
    }

    @GetMapping("/productos/{id}")
    public Vistas.Producto producto(@PathVariable long id, HttpServletRequest r) {
        return inventario.producto(ctx(r), id);
    }

    @PostMapping("/productos")
    @ResponseStatus(HttpStatus.CREATED)
    public Vistas.Producto crearProducto(@RequestBody ProductoRequest b, HttpServletRequest r) {
        return inventario.crearProducto(ctx(r), b.aDominio());
    }

    @PutMapping("/productos/{id}")
    public Vistas.Producto actualizarProducto(@PathVariable long id, @RequestBody ProductoRequest b, HttpServletRequest r) {
        return inventario.actualizarProducto(ctx(r), id, b.aDominio());
    }

    @PostMapping("/productos/{id}/activar")
    public Vistas.Producto activarProducto(@PathVariable long id, HttpServletRequest r) {
        return inventario.activarProducto(ctx(r), id, true);
    }

    @PostMapping("/productos/{id}/desactivar")
    public Vistas.Producto desactivarProducto(@PathVariable long id, HttpServletRequest r) {
        return inventario.activarProducto(ctx(r), id, false);
    }

    // ── Existencias ──

    @GetMapping("/stock")
    public List<Vistas.Stock> stock(@RequestParam(required = false) Long bodegaId,
                                    @RequestParam(required = false) Long productoId,
                                    @RequestParam(defaultValue = "true") boolean soloConExistencia, HttpServletRequest r) {
        return inventario.stock(ctx(r), bodegaId, productoId, soloConExistencia);
    }

    @GetMapping("/kardex")
    public Vistas.Pagina<Vistas.Kardex> kardex(@RequestParam(required = false) Long productoId,
                                               @RequestParam(required = false) Long bodegaId,
                                               @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate desde,
                                               @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate hasta,
                                               @RequestParam(required = false) Integer pagina,
                                               @RequestParam(required = false) Integer tamano, HttpServletRequest r) {
        return inventario.kardex(ctx(r), new Filtros.Kardex(productoId, bodegaId, desde, hasta, Filtros.pagina(pagina),
                Filtros.tamano(tamano)));
    }

    // ── Proveedores ──

    public record ProveedorRequest(String ruc, String nombre, String nombreComercial, String telefono, String email,
                                   Boolean activo) {
    }

    @GetMapping("/proveedores")
    public List<Vistas.Proveedor> proveedores(@RequestParam(required = false) String q, HttpServletRequest r) {
        return inventario.proveedores(ctx(r), q);
    }

    @PostMapping("/proveedores")
    @ResponseStatus(HttpStatus.CREATED)
    public Vistas.Proveedor crearProveedor(@RequestBody ProveedorRequest b, HttpServletRequest r) {
        return inventario.crearProveedor(ctx(r), b.ruc(), b.nombre(), b.nombreComercial(), b.telefono(), b.email());
    }

    @PatchMapping("/proveedores/{id}")
    public Vistas.Proveedor actualizarProveedor(@PathVariable long id, @RequestBody ProveedorRequest b, HttpServletRequest r) {
        return inventario.actualizarProveedor(ctx(r), id, b.nombre(), b.nombreComercial(), b.telefono(), b.email(),
                b.activo());
    }

    // ── Compras ──

    public record LineaCompraRequest(Long productoId, String codigoProveedor, String descripcion, BigDecimal cantidad,
                                     BigDecimal precioUnitario, BigDecimal descuento, BigDecimal tarifaIva,
                                     BigDecimal factorConversion) {
    }

    public record CompraRequest(Long proveedorId, String numeroFactura,
                                @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate fecha,
                                List<LineaCompraRequest> lineas) {
    }

    @GetMapping("/compras")
    public Vistas.Pagina<Vistas.Compra> compras(@RequestParam(required = false) Long proveedorId,
                                                @RequestParam(required = false) String estado,
                                                @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate desde,
                                                @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate hasta,
                                                @RequestParam(required = false) String q,
                                                @RequestParam(required = false) Integer pagina,
                                                @RequestParam(required = false) Integer tamano, HttpServletRequest r) {
        return inventario.compras(ctx(r), new Filtros.Compras(proveedorId, estado, desde, hasta, q,
                Filtros.pagina(pagina), Filtros.tamano(tamano)));
    }

    @GetMapping("/compras/{id}")
    public Vistas.Compra compra(@PathVariable long id, HttpServletRequest r) {
        return inventario.compra(ctx(r), id);
    }

    @PostMapping("/compras")
    @ResponseStatus(HttpStatus.CREATED)
    public Vistas.Compra crearCompra(@RequestBody CompraRequest b, HttpServletRequest r) {
        List<CompraManual.Linea> lineas = b.lineas() == null ? List.of() : b.lineas().stream()
                .map(l -> new CompraManual.Linea(l.productoId(), l.codigoProveedor(), l.descripcion(), l.cantidad(),
                        l.precioUnitario(), l.descuento(), l.tarifaIva(), l.factorConversion()))
                .toList();
        return inventario.crearCompra(ctx(r), new CompraManual(b.proveedorId() == null ? 0 : b.proveedorId(),
                b.numeroFactura(), b.fecha(), lineas));
    }

    public record AsignarProductoRequest(Long productoId, BigDecimal factorConversion, Boolean recordar) {
    }

    @PutMapping("/compras/{id}/lineas/{lineaId}/producto")
    public Vistas.Compra asignarProducto(@PathVariable long id, @PathVariable long lineaId,
                                         @RequestBody AsignarProductoRequest b, HttpServletRequest r) {
        if (b.productoId() == null) {
            throw com.serlogin.api.flota.shared.domain.exceptions.ValidationException.required("productoId");
        }
        return inventario.asignarProducto(ctx(r), id, lineaId, b.productoId(), b.factorConversion(),
                !Boolean.FALSE.equals(b.recordar()));
    }

    @PostMapping("/compras/{id}/anular")
    public Vistas.Compra anularCompra(@PathVariable long id, HttpServletRequest r) {
        return inventario.anularCompra(ctx(r), id);
    }

    public record IngresoRequest(Long bodegaId, List<IngresoLinea> lineas, String observacion) {
    }

    /** Recibe en bodega lo facturado: todo lo pendiente, o las cantidades indicadas por línea de factura. */
    @PostMapping("/compras/{id}/ingresos")
    @ResponseStatus(HttpStatus.CREATED)
    public Vistas.Movimiento ingresar(@PathVariable long id, @RequestBody IngresoRequest b, HttpServletRequest r) {
        if (b.bodegaId() == null) {
            throw com.serlogin.api.flota.shared.domain.exceptions.ValidationException.required("bodegaId");
        }
        return inventario.ingresarCompra(ctx(r), id, b.bodegaId(), b.lineas(), b.observacion());
    }

    // ── Movimientos ──

    public record LineaMovimientoRequest(Long productoId, BigDecimal cantidad, BigDecimal costoUnitario,
                                         BigDecimal precioVenta, String observacion) {
    }

    public record MovimientoRequest(String tipo, @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate fecha,
                                    Long bodegaOrigenId, Long bodegaDestinoId, String observacion, String concepto,
                                    List<LineaMovimientoRequest> lineas, Boolean confirmar) {
    }

    @GetMapping("/movimientos")
    public Vistas.Pagina<Vistas.Movimiento> movimientos(@RequestParam(required = false) String tipo,
                                                        @RequestParam(required = false) String estado,
                                                        @RequestParam(required = false) Long bodegaId,
                                                        @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate desde,
                                                        @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate hasta,
                                                        @RequestParam(required = false) Integer pagina,
                                                        @RequestParam(required = false) Integer tamano,
                                                        HttpServletRequest r) {
        return inventario.movimientos(ctx(r), new Filtros.Movimientos(tipo, estado, bodegaId, desde, hasta,
                Filtros.pagina(pagina), Filtros.tamano(tamano)));
    }

    @GetMapping("/movimientos/{id}")
    public Vistas.Movimiento movimiento(@PathVariable long id, HttpServletRequest r) {
        return inventario.movimiento(ctx(r), id);
    }

    @PostMapping("/movimientos")
    @ResponseStatus(HttpStatus.CREATED)
    public Vistas.Movimiento crearMovimiento(@RequestBody MovimientoRequest b, HttpServletRequest r) {
        List<NuevoMovimiento.Linea> lineas = b.lineas() == null ? List.of() : b.lineas().stream()
                .map(l -> new NuevoMovimiento.Linea(l.productoId() == null ? 0 : l.productoId(), l.cantidad(),
                        l.costoUnitario(), l.precioVenta(), l.observacion()))
                .toList();
        return inventario.crearMovimiento(ctx(r), new NuevoMovimiento(b.tipo(), b.fecha(), b.bodegaOrigenId(),
                b.bodegaDestinoId(), b.observacion(), b.concepto(), lineas), Boolean.TRUE.equals(b.confirmar()));
    }

    @PostMapping("/movimientos/{id}/confirmar")
    public Vistas.Movimiento confirmar(@PathVariable long id, HttpServletRequest r) {
        return inventario.confirmar(ctx(r), id);
    }

    @PostMapping("/movimientos/{id}/recibir")
    public Vistas.Movimiento recibir(@PathVariable long id, HttpServletRequest r) {
        return inventario.recibir(ctx(r), id);
    }

    @PostMapping("/movimientos/{id}/anular")
    public Vistas.Movimiento anular(@PathVariable long id, HttpServletRequest r) {
        return inventario.anular(ctx(r), id);
    }

    @DeleteMapping("/movimientos/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void borrar(@PathVariable long id, HttpServletRequest r) {
        inventario.borrarBorrador(ctx(r), id);
    }
}

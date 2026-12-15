package com.serlogin.api.inventario.application;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.NotFoundException;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.flota.shared.domain.validation.Textos;
import com.serlogin.api.inventario.application.out.InventarioRepositoryPort;
import com.serlogin.api.inventario.application.out.InventarioRepositoryPort.IngresoLinea;
import com.serlogin.api.inventario.domain.CompraManual;
import com.serlogin.api.inventario.domain.NuevoMovimiento;
import com.serlogin.api.inventario.domain.NuevoProducto;
import com.serlogin.api.inventario.domain.Ruc;

import java.math.BigDecimal;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * Casos de uso de inventario y compras (ítem 1.4): repuestos y herramientas por clase, compras, ingresos, egresos,
 * transferencias a las maletas de los técnicos y kárdex. El stock nunca queda negativo: lo impide la base
 * (ck_stock_no_negativo y aplicar_kardex) y aquí se traduce a un 409 con el mensaje de la base.
 */
public class InventarioService {

    private static final Set<String> TIPOS_BODEGA = Set.of("principal", "maleta", "otra");

    private final InventarioRepositoryPort repo;

    public InventarioService(InventarioRepositoryPort repo) {
        this.repo = repo;
    }

    // ── Catálogos ──

    public List<Vistas.Categoria> categorias(Contexto c) {
        return repo.categorias(c);
    }

    public Vistas.Categoria crearCategoria(Contexto c, String nombre, Boolean excluida) {
        return repo.crearCategoria(c, obligatorio(nombre, "nombre"), Boolean.TRUE.equals(excluida));
    }

    public Vistas.Categoria actualizarCategoria(Contexto c, long id, String nombre, Boolean activo, Boolean excluida) {
        return repo.actualizarCategoria(c, id, Textos.opcional(nombre), activo, excluida);
    }

    public List<Vistas.Marca> marcas(Contexto c) {
        return repo.marcas(c);
    }

    public Vistas.Marca crearMarca(Contexto c, String nombre) {
        return repo.crearMarca(c, obligatorio(nombre, "nombre"));
    }

    public List<Vistas.Bodega> bodegas(Contexto c, boolean incluirInactivas) {
        return repo.bodegas(c, incluirInactivas);
    }

    /** Una sola bodega principal activa por organización y una maleta por técnico: lo garantiza la base. */
    public Vistas.Bodega crearBodega(Contexto c, String codigo, String nombre, String tipo, Long responsableId,
                                     String direccion) {
        String t = tipo == null ? "otra" : tipo.strip().toLowerCase(Locale.ROOT);
        if (!TIPOS_BODEGA.contains(t)) {
            throw new ValidationException("El tipo de bodega debe ser principal, maleta u otra");
        }
        if (t.equals("maleta") && responsableId == null) {
            throw new ValidationException("Una maleta necesita el técnico responsable");
        }
        return repo.crearBodega(c, obligatorio(codigo, "código").toUpperCase(Locale.ROOT), obligatorio(nombre, "nombre"),
                t, responsableId, Textos.opcional(direccion));
    }

    public Vistas.Bodega actualizarBodega(Contexto c, long id, String nombre, String direccion, Boolean activo) {
        return repo.actualizarBodega(c, id, Textos.opcional(nombre), Textos.opcional(direccion), activo);
    }

    // ── Productos ──

    public Vistas.Pagina<Vistas.Producto> productos(Contexto c, Filtros.Productos f) {
        return repo.productos(c, f);
    }

    public Vistas.Producto producto(Contexto c, long id) {
        return repo.producto(c, id).orElseThrow(() -> new NotFoundException("No existe el producto " + id));
    }

    public Vistas.Producto crearProducto(Contexto c, NuevoProducto p) {
        return producto(c, repo.crearProducto(c, p));
    }

    public Vistas.Producto actualizarProducto(Contexto c, long id, NuevoProducto p) {
        producto(c, id);
        repo.actualizarProducto(c, id, p);
        return producto(c, id);
    }

    public Vistas.Producto activarProducto(Contexto c, long id, boolean activo) {
        producto(c, id);
        repo.activarProducto(c, id, activo);
        return producto(c, id);
    }

    // ── Existencias ──

    public List<Vistas.Stock> stock(Contexto c, Long bodegaId, Long productoId, boolean soloConExistencia) {
        return repo.stock(c, bodegaId, productoId, soloConExistencia);
    }

    public Vistas.Pagina<Vistas.Kardex> kardex(Contexto c, Filtros.Kardex f) {
        if (f.desde() != null && f.hasta() != null && f.hasta().isBefore(f.desde())) {
            throw new ValidationException("La fecha final no puede ser anterior a la inicial");
        }
        return repo.kardex(c, f);
    }

    // ── Proveedores ──

    public List<Vistas.Proveedor> proveedores(Contexto c, String texto) {
        return repo.proveedores(c, Textos.opcional(texto));
    }

    public Vistas.Proveedor crearProveedor(Contexto c, String ruc, String nombre, String nombreComercial, String telefono,
                                           String email) {
        return repo.crearProveedor(c, Ruc.normalizar(ruc), obligatorio(nombre, "nombre"), Textos.opcional(nombreComercial),
                Textos.opcional(telefono), Textos.opcional(email));
    }

    public Vistas.Proveedor actualizarProveedor(Contexto c, long id, String nombre, String nombreComercial,
                                                String telefono, String email, Boolean activo) {
        return repo.actualizarProveedor(c, id, Textos.opcional(nombre), Textos.opcional(nombreComercial),
                Textos.opcional(telefono), Textos.opcional(email), activo);
    }

    // ── Compras ──

    public Vistas.Pagina<Vistas.Compra> compras(Contexto c, Filtros.Compras f) {
        return repo.compras(c, f);
    }

    public Vistas.Compra compra(Contexto c, long id) {
        return repo.compra(c, id).orElseThrow(() -> new NotFoundException("No existe la compra " + id));
    }

    public Vistas.Compra crearCompra(Contexto c, CompraManual compra) {
        return compra(c, repo.crearCompra(c, compra));
    }

    public Vistas.Compra asignarProducto(Contexto c, long compraId, long lineaId, long productoId,
                                         BigDecimal factorConversion, boolean recordar) {
        if (factorConversion != null && factorConversion.signum() <= 0) {
            throw new ValidationException("El factor de conversión debe ser mayor que cero");
        }
        compra(c, compraId);
        repo.asignarProductoALinea(c, compraId, lineaId, productoId, factorConversion, recordar);
        return compra(c, compraId);
    }

    public Vistas.Compra anularCompra(Contexto c, long compraId) {
        compra(c, compraId);
        repo.anularCompra(c, compraId);
        return compra(c, compraId);
    }

    public Vistas.Movimiento ingresarCompra(Contexto c, long compraId, long bodegaId, List<IngresoLinea> lineas,
                                            String observacion) {
        compra(c, compraId);
        for (IngresoLinea l : lineas == null ? List.<IngresoLinea>of() : lineas) {
            if (l.cantidad() == null || l.cantidad().signum() <= 0) {
                throw new ValidationException("La cantidad a ingresar debe ser mayor que cero");
            }
        }
        long id = repo.ingresarCompra(c, compraId, bodegaId, lineas == null ? List.of() : lineas, Textos.opcional(observacion));
        return movimiento(c, id);
    }

    // ── Movimientos ──

    public Vistas.Pagina<Vistas.Movimiento> movimientos(Contexto c, Filtros.Movimientos f) {
        return repo.movimientos(c, f);
    }

    public Vistas.Movimiento movimiento(Contexto c, long id) {
        return repo.movimiento(c, id).orElseThrow(() -> new NotFoundException("No existe el movimiento " + id));
    }

    /** Crea el movimiento en borrador; con confirmar=true lo confirma en el mismo paso. */
    public Vistas.Movimiento crearMovimiento(Contexto c, NuevoMovimiento m, boolean confirmar) {
        return movimiento(c, repo.crearMovimiento(c, m, confirmar));
    }

    public Vistas.Movimiento confirmar(Contexto c, long id) {
        movimiento(c, id);
        repo.confirmarMovimiento(c, id);
        return movimiento(c, id);
    }

    /** El técnico confirma que recibió en su maleta una transferencia "por confirmar". */
    public Vistas.Movimiento recibir(Contexto c, long id) {
        movimiento(c, id);
        repo.recibirMovimiento(c, id);
        return movimiento(c, id);
    }

    public Vistas.Movimiento anular(Contexto c, long id) {
        movimiento(c, id);
        repo.anularMovimiento(c, id);
        return movimiento(c, id);
    }

    public void borrarBorrador(Contexto c, long id) {
        movimiento(c, id);
        repo.borrarBorrador(c, id);
    }

    private static String obligatorio(String texto, String campo) {
        String t = Textos.opcional(texto);
        if (t == null) {
            throw ValidationException.required(campo);
        }
        return t;
    }
}

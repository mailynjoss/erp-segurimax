package com.serlogin.api.ordenes.infrastructure.web;

import com.serlogin.api.acceso.domain.UsuarioAutenticado;
import com.serlogin.api.acceso.infrastructure.web.ContextoTokenResolver;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.inventario.application.Filtros;
import com.serlogin.api.ordenes.application.OrdenesService;
import com.serlogin.api.ordenes.application.OrdenesService.Actor;
import com.serlogin.api.ordenes.application.VistasOrdenes;
import com.serlogin.api.ordenes.application.out.OrdenesRepositoryPort;
import com.serlogin.api.ordenes.domain.LineaOrden;
import com.serlogin.api.ordenes.domain.Mediciones;
import com.serlogin.api.ordenes.domain.NuevaOrden;
import com.serlogin.api.ordenes.domain.ParametrosAceite;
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

/** API de órdenes de trabajo, historial por moto y control de aceite. Permisos por ruta en ReglasDePermiso. */
@RestController
@RequestMapping("/api/ordenes")
public class OrdenesController {

    /** Con este permiso se gestionan las órdenes de todos los técnicos y se anulan. */
    static final String PERMISO_SUPERVISA = "inventario.ordenes:aprobar";

    private final OrdenesService ordenes;

    public OrdenesController(OrdenesService ordenes) {
        this.ordenes = ordenes;
    }

    private static Contexto ctx(HttpServletRequest r) {
        return ContextoTokenResolver.contexto(r);
    }

    private static Actor actor(HttpServletRequest r) {
        UsuarioAutenticado u = ContextoTokenResolver.usuario(r);
        return new Actor(ContextoTokenResolver.contexto(r), u.tiene(PERMISO_SUPERVISA));
    }

    public record MedicionesRequest(BigDecimal mmLlantaDelantera, BigDecimal mmLlantaTrasera, BigDecimal bateriaV,
                                    BigDecimal compresionPsi, BigDecimal bujiaKohm) {
        Mediciones aDominio() {
            return new Mediciones(mmLlantaDelantera, mmLlantaTrasera, bateriaV, compresionPsi, bujiaKohm);
        }
    }

    @GetMapping
    public VistasOrdenes.Pagina<VistasOrdenes.Orden> listar(@RequestParam(required = false) Long cooperativaId,
                                                            @RequestParam(required = false) String estado,
                                                            @RequestParam(required = false) Long vehiculoId,
                                                            @RequestParam(required = false) Long tecnicoId,
                                                            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate desde,
                                                            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate hasta,
                                                            @RequestParam(required = false) String q,
                                                            @RequestParam(required = false) Integer pagina,
                                                            @RequestParam(required = false) Integer tamano,
                                                            HttpServletRequest r) {
        return ordenes.ordenes(ctx(r), new OrdenesRepositoryPort.Filtro(cooperativaId, estado, vehiculoId, tecnicoId, desde, hasta, q,
                Filtros.pagina(pagina), Filtros.tamano(tamano)));
    }

    @GetMapping("/{id}")
    public VistasOrdenes.Orden ver(@PathVariable long id, HttpServletRequest r) {
        return ordenes.orden(ctx(r), id);
    }

    public record AbrirRequest(Long vehiculoId, Long tipoServicioId, Integer kmApertura, Long tecnicoId, Long maletaId,
                               Long conductorId, String tecnicoExterno, String observacion) {
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public VistasOrdenes.Orden abrir(@RequestBody AbrirRequest b, HttpServletRequest r) {
        return ordenes.abrir(actor(r), new NuevaOrden(b.vehiculoId() == null ? 0 : b.vehiculoId(),
                b.tipoServicioId() == null ? 0 : b.tipoServicioId(), b.kmApertura() == null ? -1 : b.kmApertura(),
                b.tecnicoId(), b.maletaId(), b.conductorId(), b.tecnicoExterno(), b.observacion()));
    }

    public record ActualizarRequest(MedicionesRequest mediciones, String observacion, String tecnicoExterno,
                                    Boolean incompleta) {
    }

    @PatchMapping("/{id}")
    public VistasOrdenes.Orden actualizar(@PathVariable long id, @RequestBody ActualizarRequest b, HttpServletRequest r) {
        return ordenes.actualizar(actor(r), id, b.mediciones() == null ? null : b.mediciones().aDominio(),
                b.observacion(), b.tecnicoExterno(), b.incompleta());
    }

    @PostMapping("/{id}/iniciar")
    public VistasOrdenes.Orden iniciar(@PathVariable long id, HttpServletRequest r) {
        return ordenes.iniciar(actor(r), id);
    }

    public record LineaRequest(String tipo, Long productoId, String descripcion, BigDecimal cantidad, BigDecimal costo) {
    }

    @PostMapping("/{id}/lineas")
    @ResponseStatus(HttpStatus.CREATED)
    public VistasOrdenes.Orden agregarLinea(@PathVariable long id, @RequestBody LineaRequest b, HttpServletRequest r) {
        return ordenes.agregarLinea(actor(r), id, new LineaOrden(b.tipo(), b.productoId(), b.descripcion(), b.cantidad(),
                b.costo()));
    }

    @DeleteMapping("/{id}/lineas/{lineaId}")
    public VistasOrdenes.Orden quitarLinea(@PathVariable long id, @PathVariable long lineaId, HttpServletRequest r) {
        return ordenes.quitarLinea(actor(r), id, lineaId);
    }

    public record CerrarRequest(Integer kmCierre, MedicionesRequest mediciones) {
    }

    @PostMapping("/{id}/cerrar")
    public VistasOrdenes.Orden cerrar(@PathVariable long id, @RequestBody CerrarRequest b, HttpServletRequest r) {
        return ordenes.cerrar(actor(r), id, b.kmCierre(), b.mediciones() == null ? null : b.mediciones().aDominio());
    }

    public record AnularRequest(String motivo) {
    }

    @PostMapping("/{id}/anular")
    public VistasOrdenes.Orden anular(@PathVariable long id, @RequestBody(required = false) AnularRequest b,
                                      HttpServletRequest r) {
        return ordenes.anular(actor(r), id, b == null ? null : b.motivo());
    }

    // ── Catálogos, historial y aceite ──

    @GetMapping("/tipos-servicio")
    public List<VistasOrdenes.TipoServicio> tiposServicio(HttpServletRequest r) {
        return ordenes.tiposServicio(ctx(r));
    }

    @GetMapping("/historial/{vehiculoId}")
    public VistasOrdenes.Historial historial(@PathVariable long vehiculoId, HttpServletRequest r) {
        return ordenes.historial(ctx(r), vehiculoId);
    }

    @GetMapping("/aceite")
    public List<VistasOrdenes.EstadoAceite> aceite(@RequestParam(required = false) String estado,
                                                   @RequestParam(required = false) Long cooperativaId,
                                                   HttpServletRequest r) {
        return ordenes.aceite(ctx(r), estado, cooperativaId);
    }

    @GetMapping("/parametros-aceite")
    public ParametrosAceite parametrosAceite(HttpServletRequest r) {
        return ordenes.parametrosAceite(ctx(r));
    }

    @PutMapping("/parametros-aceite")
    public ParametrosAceite guardarParametrosAceite(@RequestBody ParametrosAceite p, HttpServletRequest r) {
        return ordenes.guardarParametrosAceite(ctx(r), p);
    }
}

package com.serlogin.api.ordenes.application;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.ConflictException;
import com.serlogin.api.flota.shared.domain.exceptions.ForbiddenException;
import com.serlogin.api.flota.shared.domain.exceptions.NotFoundException;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.flota.shared.domain.validation.Textos;
import com.serlogin.api.ordenes.application.out.OrdenesRepositoryPort;
import com.serlogin.api.ordenes.domain.LineaOrden;
import com.serlogin.api.ordenes.domain.Mediciones;
import com.serlogin.api.ordenes.domain.NuevaOrden;
import com.serlogin.api.ordenes.domain.ParametrosAceite;

import java.util.List;
import java.util.Set;

/**
 * Órdenes de trabajo (ítem 1.5): registro por moto con medidas, trabajo realizado, repuestos y técnico responsable,
 * fotos y anexos (módulo archivos), historial y reporte por moto, y control de aceite con indicadores ajustables.
 * <p>
 * Un técnico gestiona solo sus órdenes. Quien tiene inventario.ordenes:aprobar (supervisor, administrador) gestiona
 * todas, abre órdenes a nombre de otro técnico y anula.
 */
public class OrdenesService {

    private static final Set<String> ESTADOS = Set.of("abierta", "en_proceso", "cerrada", "anulada");
    private static final Set<String> ESTADOS_ACEITE = Set.of("al_dia", "preventivo", "vencido", "sin_registro");

    private final OrdenesRepositoryPort repo;

    public OrdenesService(OrdenesRepositoryPort repo) {
        this.repo = repo;
    }

    /** Quién actúa y si puede gestionar órdenes ajenas. */
    public record Actor(Contexto contexto, boolean gestionaTodas) {
        long usuarioId() {
            if (contexto.usuarioId() == null) {
                throw new ForbiddenException("La operación necesita un usuario identificado");
            }
            return contexto.usuarioId();
        }
    }

    public VistasOrdenes.Pagina<VistasOrdenes.Orden> ordenes(Contexto c, OrdenesRepositoryPort.Filtro f) {
        if (f.estado() != null && !ESTADOS.contains(f.estado())) {
            throw new ValidationException("Estado no válido: " + f.estado());
        }
        return repo.ordenes(c, f);
    }

    public VistasOrdenes.Orden orden(Contexto c, long id) {
        return repo.orden(c, id).orElseThrow(() -> new NotFoundException("No existe la orden " + id));
    }

    public VistasOrdenes.Orden abrir(Actor a, NuevaOrden pedida) {
        long tecnico = pedida.tecnicoId() == null ? a.usuarioId() : pedida.tecnicoId();
        if (tecnico != a.usuarioId() && !a.gestionaTodas()) {
            throw new ForbiddenException("Solo un supervisor abre órdenes a nombre de otro técnico");
        }
        long maleta = pedida.maletaId() != null ? pedida.maletaId()
                : repo.maletaDe(a.contexto(), tecnico, pedida.vehiculoId()).orElseThrow(() -> new ConflictException(
                "El técnico no tiene una maleta activa en la cooperativa de la moto: créela en inventario antes de abrir órdenes"));
        NuevaOrden completa = new NuevaOrden(pedida.vehiculoId(), pedida.tipoServicioId(), pedida.kmApertura(), tecnico,
                maleta, pedida.conductorId(), pedida.tecnicoExterno(), pedida.observacion());
        return orden(a.contexto(), repo.abrir(a.contexto(), completa));
    }

    public VistasOrdenes.Orden actualizar(Actor a, long id, Mediciones m, String observacion, String tecnicoExterno,
                                          Boolean incompleta) {
        propia(a, id);
        repo.actualizar(a.contexto(), id, m == null ? Mediciones.NINGUNA : m, Textos.opcional(observacion),
                Textos.opcional(tecnicoExterno), incompleta);
        return orden(a.contexto(), id);
    }

    public VistasOrdenes.Orden iniciar(Actor a, long id) {
        propia(a, id);
        repo.iniciar(a.contexto(), id);
        return orden(a.contexto(), id);
    }

    public VistasOrdenes.Orden agregarLinea(Actor a, long id, LineaOrden linea) {
        propia(a, id);
        repo.agregarLinea(a.contexto(), id, linea);
        return orden(a.contexto(), id);
    }

    public VistasOrdenes.Orden quitarLinea(Actor a, long id, long lineaId) {
        propia(a, id);
        repo.quitarLinea(a.contexto(), id, lineaId);
        return orden(a.contexto(), id);
    }

    /** Cierra la orden: descuenta los repuestos de la maleta y deja la moto operativa con el km de cierre. */
    public VistasOrdenes.Orden cerrar(Actor a, long id, Integer kmCierre, Mediciones m) {
        VistasOrdenes.Orden o = propia(a, id);
        if (kmCierre == null) {
            throw ValidationException.required("kilometraje de cierre");
        }
        if (kmCierre < o.kmApertura()) {
            throw new ValidationException("El kilometraje de cierre (" + kmCierre + ") no puede ser menor que el de apertura ("
                    + o.kmApertura() + ")");
        }
        repo.cerrar(a.contexto(), id, kmCierre, m == null ? Mediciones.NINGUNA : m);
        return orden(a.contexto(), id);
    }

    public VistasOrdenes.Orden anular(Actor a, long id, String motivo) {
        orden(a.contexto(), id);
        if (!a.gestionaTodas()) {
            throw new ForbiddenException("Solo un supervisor anula órdenes");
        }
        repo.anular(a.contexto(), id, Textos.opcional(motivo));
        return orden(a.contexto(), id);
    }

    private VistasOrdenes.Orden propia(Actor a, long id) {
        VistasOrdenes.Orden o = orden(a.contexto(), id);
        if (!a.gestionaTodas() && o.tecnicoId() != a.usuarioId()) {
            throw new ForbiddenException("La orden " + o.numero() + " es de otro técnico");
        }
        return o;
    }

    // ── Catálogos, aceite e historial ──

    public List<VistasOrdenes.TipoServicio> tiposServicio(Contexto c) {
        return repo.tiposServicio(c);
    }

    public List<VistasOrdenes.EstadoAceite> aceite(Contexto c, String estado, Long cooperativaId) {
        if (estado != null && !ESTADOS_ACEITE.contains(estado)) {
            throw new ValidationException("Estado de aceite no válido. Use uno de " + ESTADOS_ACEITE);
        }
        return repo.aceite(c, estado, cooperativaId);
    }

    public ParametrosAceite parametrosAceite(Contexto c) {
        return repo.parametrosAceite(c);
    }

    public ParametrosAceite guardarParametrosAceite(Contexto c, ParametrosAceite p) {
        c.exigirPlataforma("cambiar los indicadores del aceite");
        repo.guardarParametrosAceite(c, p);
        return repo.parametrosAceite(c);
    }

    public VistasOrdenes.Historial historial(Contexto c, long vehiculoId) {
        return repo.historial(c, vehiculoId).orElseThrow(() -> new NotFoundException("No existe el vehículo " + vehiculoId));
    }
}

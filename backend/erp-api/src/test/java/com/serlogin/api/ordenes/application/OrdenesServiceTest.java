package com.serlogin.api.ordenes.application;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.ConflictException;
import com.serlogin.api.flota.shared.domain.exceptions.ForbiddenException;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.ordenes.application.OrdenesService.Actor;
import com.serlogin.api.ordenes.application.out.OrdenesRepositoryPort;
import com.serlogin.api.ordenes.domain.LineaOrden;
import com.serlogin.api.ordenes.domain.Mediciones;
import com.serlogin.api.ordenes.domain.NuevaOrden;
import com.serlogin.api.ordenes.domain.ParametrosAceite;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class OrdenesServiceTest {

    private static final long TECNICO = 10;
    private static final long OTRO_TECNICO = 11;

    /** Repositorio en memoria: lo justo para las reglas del servicio (la base hace el resto). */
    static class Memoria implements OrdenesRepositoryPort {
        final Map<Long, VistasOrdenes.Orden> ordenes = new HashMap<>();
        final Map<Long, Long> maletas = new HashMap<>(Map.of(TECNICO, 100L));
        String ultimoEstado;
        long secuencia = 0;

        VistasOrdenes.Orden orden(long id, long tecnico, int km, String estado) {
            return new VistasOrdenes.Orden(id, "OT-" + id, estado, 1, "DEM0001", 2L, "Coop", 1, "Aceite", tecnico, "T",
                    maletas.getOrDefault(tecnico, 0L), "M", null, null, km, null, null, null, null, null, null, null, null,
                    null, false, null, BigDecimal.ZERO, List.of(), List.of());
        }

        @Override public VistasOrdenes.Pagina<VistasOrdenes.Orden> ordenes(Contexto c, Filtro f) { return null; }
        @Override public Optional<VistasOrdenes.Orden> orden(Contexto c, long id) { return Optional.ofNullable(ordenes.get(id)); }
        @Override public Optional<Long> maletaDe(Contexto c, long tecnicoId, long vehiculoId) { return Optional.ofNullable(maletas.get(tecnicoId)); }
        @Override public long abrir(Contexto c, NuevaOrden o) {
            long id = ++secuencia;
            ordenes.put(id, orden(id, o.tecnicoId(), o.kmApertura(), "abierta"));
            return id;
        }
        @Override public void actualizar(Contexto c, long id, Mediciones m, String o, String t, Boolean i) { }
        @Override public void iniciar(Contexto c, long id) { ultimoEstado = "en_proceso"; }
        @Override public void cerrar(Contexto c, long id, int km, Mediciones m) { ultimoEstado = "cerrada"; }
        @Override public void anular(Contexto c, long id, String motivo) { ultimoEstado = "anulada"; }
        @Override public long agregarLinea(Contexto c, long id, LineaOrden l) { return 1; }
        @Override public void quitarLinea(Contexto c, long id, long lineaId) { }
        @Override public List<VistasOrdenes.TipoServicio> tiposServicio(Contexto c) { return List.of(); }
        @Override public List<VistasOrdenes.EstadoAceite> aceite(Contexto c, String e, Long coop) { return List.of(); }
        @Override public ParametrosAceite parametrosAceite(Contexto c) { return new ParametrosAceite(3000, 90, new BigDecimal("0.8")); }
        @Override public void guardarParametrosAceite(Contexto c, ParametrosAceite p) { }
        @Override public Optional<VistasOrdenes.Historial> historial(Contexto c, long v) { return Optional.empty(); }
    }

    private final Memoria repo = new Memoria();
    private final OrdenesService service = new OrdenesService(repo);
    private final Actor tecnico = new Actor(Contexto.cooperativa(2, TECNICO), false);
    private final Actor supervisor = new Actor(Contexto.cooperativa(2, 50L), true);

    @Test
    void el_tecnico_abre_a_su_nombre_con_su_maleta() {
        VistasOrdenes.Orden o = service.abrir(tecnico, new NuevaOrden(1, 1, 100, null, null, null, null, null));
        assertEquals(TECNICO, o.tecnicoId());
        assertEquals(100L, o.maletaId());
    }

    @Test
    void sin_maleta_no_se_abre() {
        assertThrows(ConflictException.class,
                () -> service.abrir(supervisor, new NuevaOrden(1, 1, 100, OTRO_TECNICO, null, null, null, null)));
    }

    @Test
    void solo_un_supervisor_abre_a_nombre_de_otro() {
        repo.maletas.put(OTRO_TECNICO, 101L);
        assertThrows(ForbiddenException.class,
                () -> service.abrir(tecnico, new NuevaOrden(1, 1, 100, OTRO_TECNICO, null, null, null, null)));
        assertEquals(OTRO_TECNICO,
                service.abrir(supervisor, new NuevaOrden(1, 1, 100, OTRO_TECNICO, null, null, null, null)).tecnicoId());
    }

    @Test
    void un_tecnico_no_toca_ordenes_ajenas() {
        repo.ordenes.put(7L, repo.orden(7, OTRO_TECNICO, 100, "abierta"));
        assertThrows(ForbiddenException.class, () -> service.cerrar(tecnico, 7, 120, null));
        service.cerrar(supervisor, 7, 120, null);
        assertEquals("cerrada", repo.ultimoEstado);
    }

    @Test
    void cerrar_exige_km_no_menor_al_de_apertura() {
        repo.ordenes.put(8L, repo.orden(8, TECNICO, 500, "abierta"));
        assertThrows(ValidationException.class, () -> service.cerrar(tecnico, 8, null, null));
        assertThrows(ValidationException.class, () -> service.cerrar(tecnico, 8, 499, null));
        service.cerrar(tecnico, 8, 500, null);
        assertEquals("cerrada", repo.ultimoEstado);
    }

    @Test
    void solo_un_supervisor_anula() {
        repo.ordenes.put(9L, repo.orden(9, TECNICO, 100, "cerrada"));
        assertThrows(ForbiddenException.class, () -> service.anular(tecnico, 9, "x"));
        service.anular(supervisor, 9, "x");
        assertEquals("anulada", repo.ultimoEstado);
    }

    @Test
    void los_indicadores_del_aceite_los_cambia_solo_serlogin() {
        ParametrosAceite p = new ParametrosAceite(2500, 60, new BigDecimal("0.85"));
        assertThrows(ForbiddenException.class, () -> service.guardarParametrosAceite(Contexto.cooperativa(2), p));
        service.guardarParametrosAceite(Contexto.plataforma(1), p);
    }
}

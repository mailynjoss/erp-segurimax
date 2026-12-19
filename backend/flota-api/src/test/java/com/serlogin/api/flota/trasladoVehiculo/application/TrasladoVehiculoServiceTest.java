package com.serlogin.api.flota.trasladoVehiculo.application;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.trasladoVehiculo.EstadoTraslado;
import com.serlogin.api.flota.shared.domain.exceptions.ForbiddenException;
import com.serlogin.api.flota.trasladoVehiculo.application.in.command.TrasladarVehiculoCommand;
import com.serlogin.api.flota.trasladoVehiculo.domain.TrasladoVehiculo;
import com.serlogin.api.flota.trasladoVehiculo.domain.exceptions.TrasladoNotFoundException;
import com.serlogin.api.flota.trasladoVehiculo.domain.exceptions.TrasladoVehiculoInvalidException;
import com.serlogin.api.flota.trasladoVehiculo.infrastructure.memory.InMemoryTrasladoVehiculoRepository;
import java.time.Clock;
import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class TrasladoVehiculoServiceTest {

    private static final LocalDate HOY = LocalDate.of(2026, 12, 1);

    private final InMemoryTrasladoVehiculoRepository repositorio = new InMemoryTrasladoVehiculoRepository();
    private final TrasladoVehiculoService servicio = new TrasladoVehiculoService(repositorio,
            Clock.fixed(Instant.parse("2026-12-01T15:00:00Z"), ZoneOffset.UTC));

    private final Contexto serlogin = Contexto.plataforma(3L, 9L);
    private final Contexto coop1 = Contexto.cooperativa(1L);
    private final Contexto coop2 = Contexto.cooperativa(2L);
    private final Contexto coop4 = Contexto.cooperativa(4L);

    // La moto 10 es de la cooperativa 1 y tiene 5200 km.
    @BeforeEach
    void preparar() {
        repositorio.registrarVehiculo(10L, 1L, 5200);
    }

    private TrasladarVehiculoCommand comando(Contexto contexto, long vehiculo, long destino, LocalDate fecha,
                                             String motivo) {
        return new TrasladarVehiculoCommand(contexto, vehiculo, destino, fecha, motivo);
    }

    private TrasladoVehiculo trasladarALa2() {
        return servicio.trasladar(comando(serlogin, 10L, 2L, HOY.minusDays(5), "Reasignación"));
    }

    @Test
    void trasladarDejaElTrasladoConOrigenDestinoKmYSolicitante() {
        TrasladoVehiculo t = trasladarALa2();

        assertEquals(10L, t.getVehiculoId());
        assertEquals(1L, t.getOrgOrigenId());
        assertEquals(2L, t.getOrgDestinoId());
        assertEquals(5200, t.getKmAlTraslado());
        assertEquals(HOY.minusDays(5), t.getFechaEfectiva());
        assertEquals(EstadoTraslado.EJECUTADO, t.getEstado());
        assertEquals(9L, t.getSolicitadoPor());
    }

    @Test
    void trasladarSinFechaUsaLaDeHoy() {
        TrasladoVehiculo t = servicio.trasladar(comando(serlogin, 10L, 2L, null, "Reasignación"));

        assertEquals(HOY, t.getFechaEfectiva());
    }

    @Test
    void elMotivoSeGuardaSinEspaciosEnLosExtremos() {
        TrasladoVehiculo t = servicio.trasladar(comando(serlogin, 10L, 2L, null, "  Reasignación  "));

        assertEquals("Reasignación", t.getMotivo());
    }

    @Test
    void trasladarConUnaCooperativaLanzaForbidden() {
        assertThrows(ForbiddenException.class,
                () -> servicio.trasladar(comando(Contexto.cooperativa(1L), 10L, 2L, null, "Reasignación")));
    }

    @Test
    void trasladarSinMotivoLanzaInvalid() {
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> servicio.trasladar(comando(serlogin, 10L, 2L, null, null)));
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> servicio.trasladar(comando(serlogin, 10L, 2L, null, "   ")));
    }

    @Test
    void trasladarConUnaFechaFuturaLanzaInvalid() {
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> servicio.trasladar(comando(serlogin, 10L, 2L, HOY.plusDays(1), "Reasignación")));
    }

    @Test
    void trasladarConIdsEnCeroLanzaInvalid() {
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> servicio.trasladar(comando(serlogin, 0L, 2L, null, "Reasignación")));
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> servicio.trasladar(comando(serlogin, 10L, 0L, null, "Reasignación")));
    }

    @Test
    void trasladarUnaMotoQueNoExisteLanzaInvalid() {
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> servicio.trasladar(comando(serlogin, 999L, 2L, null, "Reasignación")));
    }

    @Test
    void trasladarALaCooperativaQueYaLaTieneLanzaInvalid() {
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> servicio.trasladar(comando(serlogin, 10L, 1L, null, "Reasignación")));
    }

    @Test
    void unTrasladoRechazadoNoDejaRegistro() {
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> servicio.trasladar(comando(serlogin, 10L, 1L, null, "Reasignación")));

        assertTrue(servicio.listByVehiculo(serlogin, 10L).isEmpty());
    }

    @Test
    void despuesDeTrasladarLaMotoYaEsDeLaOtraCooperativa() {
        trasladarALa2();

        // La moto ya es de la 2: volver a trasladarla a la 2 es rechazado.
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> servicio.trasladar(comando(serlogin, 10L, 2L, null, "Otra vez")));
    }

    @Test
    void getByIdLoVenSusDosPartesYSerlogin() {
        long id = trasladarALa2().getTrasladoId();

        assertEquals(id, servicio.getById(coop1, id).getTrasladoId());
        assertEquals(id, servicio.getById(coop2, id).getTrasladoId());
        assertEquals(id, servicio.getById(serlogin, id).getTrasladoId());
    }

    @Test
    void getByIdDeUnaCooperativaAjenaLanzaNotFoundIgualQueSiNoExistiera() {
        long id = trasladarALa2().getTrasladoId();

        assertThrows(TrasladoNotFoundException.class, () -> servicio.getById(coop4, id));
    }

    @Test
    void getByIdConIdInexistenteLanzaNotFound() {
        assertThrows(TrasladoNotFoundException.class, () -> servicio.getById(serlogin, 999L));
    }

    @Test
    void listByVehiculoDevuelveElMasRecientePrimero() {
        long primero = servicio.trasladar(comando(serlogin, 10L, 2L, HOY.minusDays(10), "A la 2")).getTrasladoId();
        long segundo = servicio.trasladar(comando(serlogin, 10L, 1L, HOY.minusDays(2), "De vuelta")).getTrasladoId();

        List<TrasladoVehiculo> lista = servicio.listByVehiculo(serlogin, 10L);

        assertEquals(List.of(segundo, primero), lista.stream().map(TrasladoVehiculo::getTrasladoId).toList());
    }

    @Test
    void listByVehiculoSoloMuestraLosTrasladosDondeElContextoEsParte() {
        trasladarALa2();

        assertEquals(1, servicio.listByVehiculo(coop1, 10L).size());
        assertEquals(1, servicio.listByVehiculo(coop2, 10L).size());
        assertTrue(servicio.listByVehiculo(coop4, 10L).isEmpty());
    }
}

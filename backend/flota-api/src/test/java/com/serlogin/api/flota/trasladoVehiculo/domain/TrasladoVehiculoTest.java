package com.serlogin.api.flota.trasladoVehiculo.domain;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.serlogin.api.flota.shared.domain.catalog.trasladoVehiculo.EstadoTraslado;
import com.serlogin.api.flota.trasladoVehiculo.domain.exceptions.TrasladoVehiculoInvalidException;
import java.time.LocalDate;
import org.junit.jupiter.api.Test;

class TrasladoVehiculoTest {

    private static final LocalDate FECHA = LocalDate.of(2026, 12, 1);

    private static TrasladoVehiculo traslado(long id, long vehiculo, long origen, long destino, int km,
                                             String motivo, EstadoTraslado estado, Long solicitadoPor) {
        return TrasladoVehiculo.rehydrate(id, vehiculo, origen, destino, FECHA, km, motivo, estado, solicitadoPor);
    }

    private static TrasladoVehiculo valido() {
        return traslado(1, 10, 1, 2, 5200, "Reasignación", EstadoTraslado.EJECUTADO, 7L);
    }

    @Test
    void rehydrateConservaTodosLosDatos() {
        TrasladoVehiculo t = valido();

        assertEquals(1, t.getTrasladoId());
        assertEquals(10, t.getVehiculoId());
        assertEquals(1, t.getOrgOrigenId());
        assertEquals(2, t.getOrgDestinoId());
        assertEquals(FECHA, t.getFechaEfectiva());
        assertEquals(5200, t.getKmAlTraslado());
        assertEquals("Reasignación", t.getMotivo());
        assertEquals(EstadoTraslado.EJECUTADO, t.getEstado());
        assertEquals(7L, t.getSolicitadoPor());
    }

    @Test
    void elMotivoSeGuardaSinEspaciosEnLosExtremos() {
        assertEquals("Reasignación", traslado(1, 10, 1, 2, 0, "  Reasignación ", EstadoTraslado.EJECUTADO, null).getMotivo());
    }

    @Test
    void elSolicitanteEsOpcional() {
        assertNull(traslado(1, 10, 1, 2, 0, "Motivo", EstadoTraslado.EJECUTADO, null).getSolicitadoPor());
    }

    @Test
    void unKmEnCeroEsValido() {
        assertEquals(0, traslado(1, 10, 1, 2, 0, "Motivo", EstadoTraslado.EJECUTADO, null).getKmAlTraslado());
    }

    @Test
    void unIdEnCeroONegativoLanzaInvalid() {
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> traslado(0, 10, 1, 2, 0, "Motivo", EstadoTraslado.EJECUTADO, null));
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> traslado(1, 0, 1, 2, 0, "Motivo", EstadoTraslado.EJECUTADO, null));
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> traslado(1, 10, -1, 2, 0, "Motivo", EstadoTraslado.EJECUTADO, null));
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> traslado(1, 10, 1, 0, 0, "Motivo", EstadoTraslado.EJECUTADO, null));
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> traslado(1, 10, 1, 2, 0, "Motivo", EstadoTraslado.EJECUTADO, 0L));
    }

    @Test
    void origenYDestinoIgualesLanzaInvalid() {
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> traslado(1, 10, 2, 2, 0, "Motivo", EstadoTraslado.EJECUTADO, null));
    }

    @Test
    void unKmNegativoLanzaInvalid() {
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> traslado(1, 10, 1, 2, -1, "Motivo", EstadoTraslado.EJECUTADO, null));
    }

    @Test
    void sinMotivoLanzaInvalid() {
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> traslado(1, 10, 1, 2, 0, null, EstadoTraslado.EJECUTADO, null));
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> traslado(1, 10, 1, 2, 0, "   ", EstadoTraslado.EJECUTADO, null));
    }

    @Test
    void sinFechaOSinEstadoLanzaInvalid() {
        assertThrows(TrasladoVehiculoInvalidException.class, () -> TrasladoVehiculo.rehydrate(
                1, 10, 1, 2, null, 0, "Motivo", EstadoTraslado.EJECUTADO, null));
        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> traslado(1, 10, 1, 2, 0, "Motivo", null, null));
    }
}

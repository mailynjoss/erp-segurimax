package com.serlogin.api.flota.shared.domain.catalog.trasladoVehiculo;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import org.junit.jupiter.api.Test;

class EstadoTrasladoTest {

    @Test
    void elValorDelDdlEstaEnMinusculas() {
        assertEquals("solicitado", EstadoTraslado.SOLICITADO.valorDdl());
        assertEquals("ejecutado", EstadoTraslado.EJECUTADO.valorDdl());
        assertEquals("anulado", EstadoTraslado.ANULADO.valorDdl());
    }

    @Test
    void desdeAceptaMayusculasMinusculasYEspacios() {
        assertEquals(EstadoTraslado.EJECUTADO, EstadoTraslado.desde("ejecutado"));
        assertEquals(EstadoTraslado.EJECUTADO, EstadoTraslado.desde("  EJECUTADO "));
    }

    @Test
    void desdeConUnTextoVacioLanzaIllegalArgument() {
        assertThrows(IllegalArgumentException.class, () -> EstadoTraslado.desde(null));
        assertThrows(IllegalArgumentException.class, () -> EstadoTraslado.desde("   "));
    }

    @Test
    void desdeConUnEstadoDesconocidoLanzaIllegalArgument() {
        assertThrows(IllegalArgumentException.class, () -> EstadoTraslado.desde("pendiente"));
    }
}

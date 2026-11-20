package com.serlogin.api.flota.vehiculo.domain;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import org.junit.jupiter.api.Test;

class VehiculoTest {

    @Test
    void registrar_sin_placa_lanza_error(){
        assertThrows(IllegalArgumentException.class,
            () -> Vehiculo.registrar(1L, 1L, "  "));
    }

    @Test 
    void registrar_con_placa_valida_inicia_operativo_con_Km_cero() {
        Vehiculo vehiculo = Vehiculo.registrar(1L, 1L, "AAA001");

        assertEquals("AAA001", vehiculo.getPlaca());
        assertEquals(0, vehiculo.getKmActuales());
        assertEquals(EstadoVehiculo.OPERATIVO, vehiculo.getEstado());
    }
}

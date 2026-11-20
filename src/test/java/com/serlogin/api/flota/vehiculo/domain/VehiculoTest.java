package com.serlogin.api.flota.vehiculo.domain;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;    
import static org.junit.jupiter.api.Assertions.assertNull;


import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import org.junit.jupiter.api.Test;

class VehiculoTest {

    @Test
    void registrar_sin_placa_lanza_error(){
        assertThrows(IllegalArgumentException.class,
            () -> Vehiculo.registrar(1L, 1L, " ", null, null));
    }

    @Test 
    void registrar_con_placa_valida_inicia_operativo_con_Km_cero() {
        Vehiculo vehiculo = Vehiculo.registrar(1L, 1L, "AAA001", null, null);

        assertEquals("AAA001", vehiculo.getPlaca());
        assertEquals(0, vehiculo.getKmActuales());
        assertEquals(EstadoVehiculo.OPERATIVO, vehiculo.getEstado());
        assertNull(vehiculo.getAnio());
        assertNull(vehiculo.getCilindraje());
    }

    @Test
    void registrar_con_anio_menor_a_1900_lanza_error() {
        assertThrows(IllegalArgumentException.class,
            () -> Vehiculo.registrar(1L, 1L, "AAA001", 1800, null));
    }
    
    @Test
    void registrar_con_anio_mayor_a_2100_lanza_error() {
        assertThrows(IllegalArgumentException.class,
            () -> Vehiculo.registrar(1L, 1L, "AAA001", 2101, null));
    }

    @Test
    void registrar_con_cilindraje_cero_o_negativo_lanza_error() {
        assertThrows(IllegalArgumentException.class,
            () -> Vehiculo.registrar(1L, 1L, "AAA001", null, 0));
        assertThrows(IllegalArgumentException.class,
            () -> Vehiculo.registrar(1L, 1L, "AAA001", null, -5));
    }


    @Test
    void registrar_con_anio_y_cilindraje_validos_los_conserva() {
        Vehiculo vehiculo = Vehiculo.registrar(1L, 1L, "AAA001", 2020, 1600);

        assertEquals(2020, vehiculo.getAnio());
        assertEquals(1600, vehiculo.getCilindraje());
    }
    
}

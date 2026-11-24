package com.serlogin.api.flota.shared.domain.catalog.vehiculo;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.Arrays;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;
import org.junit.jupiter.api.Test;

class EstadoVehiculoTest {

    // Valores que acepta el CHECK de flota.vehiculo.estado (db/00_ddl_oficial.sql, ck_vehiculo_estado).
    private static final List<String> VALORES_DEL_DDL = List.of("operativo", "taller", "no_operativa", "baja");

    @Test
    void tiene_exactamente_los_estados_del_ddl() {
        Set<String> enJava = Arrays.stream(EstadoVehiculo.values())
            .map(EstadoVehiculo::valorDdl)
            .collect(Collectors.toSet());

        assertEquals(Set.copyOf(VALORES_DEL_DDL), enJava);
    }

    @Test
    void desde_acepta_cada_valor_del_ddl_tal_como_llega_de_la_base() {
        for (String valor : VALORES_DEL_DDL) {
            assertEquals(valor, EstadoVehiculo.desde(valor).valorDdl());
        }
    }

    @Test
    void desde_no_distingue_mayusculas_ni_espacios() {
        assertEquals(EstadoVehiculo.NO_OPERATIVA, EstadoVehiculo.desde("  No_Operativa "));
    }

    @Test
    void desde_un_valor_desconocido_o_vacio_lanza_error() {
        assertThrows(IllegalArgumentException.class, () -> EstadoVehiculo.desde("perdida"));
        assertThrows(IllegalArgumentException.class, () -> EstadoVehiculo.desde(" "));
        assertThrows(IllegalArgumentException.class, () -> EstadoVehiculo.desde(null));
    }
}

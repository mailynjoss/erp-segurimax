package com.serlogin.api.flota.shared.domain.catalog.vehiculo;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import java.util.Arrays;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;
import org.junit.jupiter.api.Test;

class CategoriaVehiculoTest {

    // Valores que acepta el CHECK de flota.tipo_vehiculo.categoria (db/00_ddl_oficial.sql).
    private static final List<String> VALORES_DEL_DDL =
        List.of("moto", "auto", "camioneta", "camion", "bus", "otro");

    @Test
    void tiene_exactamente_las_categorias_del_ddl() {
        Set<String> enJava = Arrays.stream(CategoriaVehiculo.values())
            .map(categoria -> categoria.name().toLowerCase())
            .collect(Collectors.toSet());

        assertEquals(Set.copyOf(VALORES_DEL_DDL), enJava);
    }

    @Test
    void desde_acepta_cada_valor_del_ddl_tal_como_llega_de_la_base() {
        for (String valor : VALORES_DEL_DDL) {
            assertEquals(valor.toUpperCase(), CategoriaVehiculo.desde(valor).name());
        }
    }

    @Test
    void desde_ignora_mayusculas_y_espacios() {
        assertEquals(CategoriaVehiculo.MOTO, CategoriaVehiculo.desde(" Moto "));
        assertEquals(CategoriaVehiculo.CAMIONETA, CategoriaVehiculo.desde("CAMIONETA"));
    }

    @Test
    void desde_texto_desconocido_lanza_error() {
        assertThrows(IllegalArgumentException.class, () -> CategoriaVehiculo.desde("triciclo"));
    }

    @Test
    void desde_camion_con_tilde_lanza_error_porque_el_ddl_lo_escribe_sin_tilde() {
        assertThrows(IllegalArgumentException.class, () -> CategoriaVehiculo.desde("camión"));
    }

    @Test
    void desde_nulo_o_vacio_lanza_error() {
        assertThrows(IllegalArgumentException.class, () -> CategoriaVehiculo.desde(null));
        assertThrows(IllegalArgumentException.class, () -> CategoriaVehiculo.desde(""));
        assertThrows(IllegalArgumentException.class, () -> CategoriaVehiculo.desde("   "));
    }
}

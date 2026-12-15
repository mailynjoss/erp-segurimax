package com.serlogin.api.inventario.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertThrows;

class NuevoMovimientoTest {

    private static NuevoMovimiento.Linea linea(long producto, String costo) {
        return new NuevoMovimiento.Linea(producto, BigDecimal.ONE, costo == null ? null : new BigDecimal(costo), null, null);
    }

    @Test
    void cada_tipo_lleva_sus_bodegas() {
        assertDoesNotThrow(() -> new NuevoMovimiento("egreso", null, 1L, null, null, null, List.of(linea(1, null))));
        assertThrows(ValidationException.class, () -> new NuevoMovimiento("egreso", null, null, 1L, null, null, List.of(linea(1, null))));
        assertThrows(ValidationException.class, () -> new NuevoMovimiento("ingreso", null, 1L, null, null, null, List.of(linea(1, "2"))));
        assertThrows(ValidationException.class, () -> new NuevoMovimiento("transferencia", null, 1L, 1L, null, null, List.of(linea(1, null))));
    }

    @Test
    void consumos_de_ordenes_y_ajustes_no_se_crean_a_mano() {
        assertThrows(ValidationException.class, () -> new NuevoMovimiento("orden_trabajo", null, 1L, null, null, null, List.of(linea(1, null))));
        assertThrows(ValidationException.class, () -> new NuevoMovimiento("ajuste", null, null, 1L, null, null, List.of(linea(1, null))));
    }

    @Test
    void un_ingreso_suelto_necesita_costo_en_cada_linea() {
        assertThrows(ValidationException.class, () -> new NuevoMovimiento("ingreso", null, null, 1L, null, null, List.of(linea(1, null))));
        assertDoesNotThrow(() -> new NuevoMovimiento("inventario_inicial", null, null, 1L, null, null, List.of(linea(1, "3.5"))));
    }

    @Test
    void un_producto_va_una_sola_vez() {
        assertThrows(ValidationException.class, () -> new NuevoMovimiento("egreso", null, 1L, null, null, null,
                List.of(linea(1, null), linea(1, null))));
    }
}

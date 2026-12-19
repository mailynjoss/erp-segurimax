package com.serlogin.api.inventario.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class NuevoProductoYRucTest {

    @Test
    void el_codigo_se_normaliza_y_hay_valores_por_defecto() {
        NuevoProducto p = new NuevoProducto("  ace-1 ", "Aceite", null, null, null, null, null, null, null, null, null);
        assertEquals("ACE-1", p.codigo());
        assertEquals("inventario", p.tipo());
        assertEquals("unidad", p.unidadMedida());
        assertEquals(new BigDecimal("15.00"), p.tarifaIva());
        assertEquals(BigDecimal.ZERO, p.stockMin());
    }

    @Test
    void reglas_del_producto() {
        assertThrows(ValidationException.class, () -> new NuevoProducto(" ", "X", null, null, null, null, null, null, null, null, null));
        assertThrows(ValidationException.class, () -> new NuevoProducto("A", "X", "otro", null, null, null, null, null, null, null, null));
        assertThrows(ValidationException.class, () -> new NuevoProducto("A", "X", null, null, null, null, "caja", null, null, null, null));
        assertThrows(ValidationException.class, () -> new NuevoProducto("A", "X", null, null, null, null, null, null, null,
                new BigDecimal("5"), new BigDecimal("2")));
    }

    @Test
    void ruc_de_10_a_13_digitos_sin_guiones() {
        assertEquals("1390000099001", Ruc.normalizar("139000-0099001"));
        assertThrows(ValidationException.class, () -> Ruc.normalizar("12345"));
        assertThrows(ValidationException.class, () -> Ruc.normalizar("13900000990A1"));
    }
}

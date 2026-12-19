package com.serlogin.api.inventario.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class CompraManualTest {

    private static CompraManual.Linea linea(String cantidad, String precio, String descuento, String iva) {
        return new CompraManual.Linea(null, null, "Repuesto", new BigDecimal(cantidad), new BigDecimal(precio),
                descuento == null ? null : new BigDecimal(descuento), iva == null ? null : new BigDecimal(iva), null);
    }

    @Test
    void la_linea_cuadra_como_exige_la_base() {
        CompraManual.Linea l = linea("3", "4.335", "1", "15");
        assertEquals(new BigDecimal("12.01"), l.totalSinImpuesto());   // 3 × 4.335 − 1 = 12.005 → 12.01
        assertEquals(new BigDecimal("1.80"), l.valorIva());              // 12.01 × 15 % = 1.8015 → 1.80
    }

    @Test
    void la_cabecera_suma_sus_lineas() {
        CompraManual c = new CompraManual(1, "001-001-000000001", LocalDate.of(2026, 12, 1),
                List.of(linea("12", "4.2", null, "15"), linea("2", "30", "5", "0")));
        assertEquals(new BigDecimal("105.40"), c.subtotal());
        assertEquals(new BigDecimal("5.00"), c.descuento());
        assertEquals(new BigDecimal("7.56"), c.iva());
        assertEquals(new BigDecimal("112.96"), c.total());
    }

    @Test
    void sin_lineas_o_con_cantidad_cero_se_rechaza() {
        assertThrows(ValidationException.class, () -> new CompraManual(1, "F1", LocalDate.now(), List.of()));
        assertThrows(ValidationException.class, () -> linea("0", "1", null, null));
        assertThrows(ValidationException.class, () -> linea("1", "-1", null, null));
    }

    @Test
    void el_descuento_no_puede_superar_el_valor_de_la_linea() {
        assertThrows(ValidationException.class, () -> linea("1", "10", "11", null));
    }

    @Test
    void numero_de_factura_y_proveedor_son_obligatorios() {
        assertThrows(ValidationException.class, () -> new CompraManual(1, "  ", LocalDate.now(), List.of(linea("1", "1", null, null))));
        assertThrows(ValidationException.class, () -> new CompraManual(0, "F1", LocalDate.now(), List.of(linea("1", "1", null, null))));
    }
}

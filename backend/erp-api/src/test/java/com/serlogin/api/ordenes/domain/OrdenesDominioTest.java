package com.serlogin.api.ordenes.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;

import static org.junit.jupiter.api.Assertions.assertDoesNotThrow;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class OrdenesDominioTest {

    @Test
    void un_repuesto_lleva_producto_y_su_costo_lo_pone_el_sistema() {
        LineaOrden l = new LineaOrden("PRODUCTO", 5L, null, null, null);
        assertEquals("producto", l.tipo());
        assertEquals(BigDecimal.ONE, l.cantidad());
        assertThrows(ValidationException.class, () -> new LineaOrden("producto", null, null, null, null));
        assertThrows(ValidationException.class, () -> new LineaOrden("producto", 5L, null, null, BigDecimal.TEN));
    }

    @Test
    void servicio_y_mano_de_obra_llevan_descripcion_y_no_producto() {
        assertDoesNotThrow(() -> new LineaOrden("mano_obra", null, "Cambio de aceite", null, new BigDecimal("5")));
        assertThrows(ValidationException.class, () -> new LineaOrden("servicio", null, "  ", null, null));
        assertThrows(ValidationException.class, () -> new LineaOrden("servicio", 3L, "Lavado", null, null));
        assertThrows(ValidationException.class, () -> new LineaOrden("otro", null, "x", null, null));
    }

    @Test
    void las_mediciones_son_positivas() {
        assertThrows(ValidationException.class, () -> new Mediciones(BigDecimal.ZERO, null, null, null, null));
        assertThrows(ValidationException.class, () -> new Mediciones(null, null, new BigDecimal("-1"), null, null));
        assertDoesNotThrow(() -> new Mediciones(null, null, null, null, BigDecimal.ZERO));
    }

    @Test
    void la_orden_necesita_moto_servicio_y_km_no_negativo() {
        assertThrows(ValidationException.class, () -> new NuevaOrden(0, 1, 10, null, null, null, null, null));
        assertThrows(ValidationException.class, () -> new NuevaOrden(1, 0, 10, null, null, null, null, null));
        assertThrows(ValidationException.class, () -> new NuevaOrden(1, 1, -1, null, null, null, null, null));
    }

    @Test
    void indicadores_de_aceite_dentro_de_rango() {
        assertDoesNotThrow(() -> new ParametrosAceite(3000, 90, new BigDecimal("0.80")));
        assertThrows(ValidationException.class, () -> new ParametrosAceite(0, 90, new BigDecimal("0.80")));
        assertThrows(ValidationException.class, () -> new ParametrosAceite(3000, 90, BigDecimal.ONE));
    }
}

package com.serlogin.api.inventario.domain;

import java.math.BigDecimal;
import java.math.RoundingMode;

/** Montos de factura: dos decimales, redondeo comercial (mitad hacia arriba), igual que el SRI y la base. */
public final class Dinero {

    private Dinero() {
    }

    public static BigDecimal redondear(BigDecimal valor) {
        return valor.setScale(2, RoundingMode.HALF_UP);
    }

    public static BigDecimal ceroSiNulo(BigDecimal valor) {
        return valor == null ? BigDecimal.ZERO : valor;
    }
}

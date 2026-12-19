package com.serlogin.api.ordenes.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

import java.math.BigDecimal;

/**
 * Medidas que el técnico toma en la moto (RF-01): milímetros de llanta delantera y trasera, voltaje de batería,
 * compresión y resistencia de bujía. Todas opcionales; si vienen, positivas (la bujía puede ser 0). Mismas reglas que
 * los CHECK de ordenes.orden_trabajo.
 */
public record Mediciones(BigDecimal mmLlantaDelantera, BigDecimal mmLlantaTrasera, BigDecimal bateriaV,
                         BigDecimal compresionPsi, BigDecimal bujiaKohm) {

    public static final Mediciones NINGUNA = new Mediciones(null, null, null, null, null);

    public Mediciones {
        positiva(mmLlantaDelantera, "milímetros de la llanta delantera");
        positiva(mmLlantaTrasera, "milímetros de la llanta trasera");
        positiva(bateriaV, "voltaje de la batería");
        positiva(compresionPsi, "compresión");
        if (bujiaKohm != null && bujiaKohm.signum() < 0) {
            throw new ValidationException("La resistencia de la bujía no puede ser negativa");
        }
    }

    private static void positiva(BigDecimal valor, String campo) {
        if (valor != null && valor.signum() <= 0) {
            throw new ValidationException("El valor de " + campo + " debe ser mayor que cero");
        }
    }
}

package com.serlogin.api.ordenes.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

import java.math.BigDecimal;

/**
 * Indicadores ajustables del control de aceite (comun.parametro): cada cuántos km y días toca el cambio, y a qué
 * porcentaje del ciclo se avisa de forma preventiva (0.80 = al 80 %). Los usa la vista flota.v_estado_aceite.
 */
public record ParametrosAceite(int cicloKm, int cicloDias, BigDecimal avisoPct) {

    public ParametrosAceite {
        if (cicloKm <= 0 || cicloKm > 100_000) {
            throw new ValidationException("El ciclo en km debe estar entre 1 y 100000");
        }
        if (cicloDias <= 0 || cicloDias > 3650) {
            throw new ValidationException("El ciclo en días debe estar entre 1 y 3650");
        }
        if (avisoPct == null || avisoPct.compareTo(new BigDecimal("0.10")) < 0 || avisoPct.compareTo(BigDecimal.ONE) >= 0) {
            throw new ValidationException("El aviso preventivo debe estar entre 0.10 y 0.99 del ciclo");
        }
    }
}

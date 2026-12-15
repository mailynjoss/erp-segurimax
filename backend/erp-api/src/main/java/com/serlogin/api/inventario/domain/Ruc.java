package com.serlogin.api.inventario.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

/** RUC o cédula del proveedor: solo dígitos, de 10 a 13 (la misma regla que ck_proveedor_ruc). */
public final class Ruc {

    private Ruc() {
    }

    public static String normalizar(String ruc) {
        String limpio = ruc == null ? "" : ruc.replaceAll("[\\s-]", "");
        if (!limpio.matches("\\d{10,13}")) {
            throw new ValidationException("El RUC debe tener de 10 a 13 dígitos");
        }
        return limpio;
    }
}

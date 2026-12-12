package com.serlogin.api.flota.shared.domain.catalog.trasladoVehiculo;

import java.util.Arrays;
import java.util.Locale;

/** Estados de flota.traslado_vehiculo.estado (ck_traslado_estado). Cada constante es el valor del DDL en mayúsculas. */
public enum EstadoTraslado {
    SOLICITADO,
    EJECUTADO,
    ANULADO;

    /** El valor tal como se guarda en la base: minúsculas, p. ej. "ejecutado". */
    public String valorDdl() {
        return name().toLowerCase(Locale.ROOT);
    }

    public static EstadoTraslado desde(String texto) {
        if (texto == null || texto.isBlank()) {
            throw new IllegalArgumentException("El estado del traslado es obligatorio");
        }
        return Arrays.stream(values())
                .filter(e -> e.name().equalsIgnoreCase(texto.trim()))
                .findFirst()
                .orElseThrow(() -> new IllegalArgumentException("Estado de traslado desconocido: " + texto));
    }
}

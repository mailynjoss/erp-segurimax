package com.serlogin.api.flota.shared.domain.catalog.vehiculo;

import java.util.Arrays;
import java.util.Locale;

/** Estados de flota.vehiculo.estado (ck_vehiculo_estado). Las constantes se llaman como el valor del DDL en mayúsculas. */
public enum EstadoVehiculo {
    OPERATIVO,
    TALLER,
    NO_OPERATIVA,
    BAJA;

    /** El valor tal como se guarda en la base: minúsculas, p. ej. "no_operativa". */
    public String valorDdl() {
        return name().toLowerCase(Locale.ROOT);
    }

    public static EstadoVehiculo desde(String texto) {
        if (texto == null || texto.isBlank()) {
            throw new IllegalArgumentException("El estado es obligatorio");
        }
        return Arrays.stream(values())
                .filter(e -> e.name().equalsIgnoreCase(texto.trim()))
                .findFirst()
                .orElseThrow(() -> new IllegalArgumentException("Estado desconocido: " + texto));
    }
}

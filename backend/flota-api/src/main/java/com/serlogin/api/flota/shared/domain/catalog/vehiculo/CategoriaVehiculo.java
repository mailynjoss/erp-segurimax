package com.serlogin.api.flota.shared.domain.catalog.vehiculo;

import java.util.Arrays;

public enum CategoriaVehiculo {
    MOTO,
    AUTO,
    CAMIONETA,
    CAMION,
    BUS,
    OTRO;

    public static CategoriaVehiculo desde(String texto) {
        if (texto == null || texto.isBlank()) {
            throw new IllegalArgumentException("La categoría es obligatoria");
        }
        return Arrays.stream(values())
                .filter(c -> c.name().equalsIgnoreCase(texto.trim()))
                .findFirst()
                .orElseThrow(() -> new IllegalArgumentException("Categoría desconocida: " + texto));
    }

}


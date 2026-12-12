package com.serlogin.api.flota.vehiculo.infrastructure.web.dto;

import jakarta.validation.constraints.NotBlank;

/** operativo, taller o no_operativa. La baja tiene su propia operación. */
public record VehiculoEstadoRequest(@NotBlank String estado) {
}

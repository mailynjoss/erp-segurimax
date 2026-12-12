package com.serlogin.api.flota.vehiculo.infrastructure.web.dto;

import jakarta.validation.constraints.NotNull;

public record VehiculoKmRequest(@NotNull Integer km) {
}

package com.serlogin.api.flota.vehiculo.infrastructure.web.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;

/**
 * Datos para registrar un vehículo. La cooperativa no viaja aquí: sale de la autenticación.
 * Las reglas de negocio (año, cilindraje, placa) las valida el dominio; aquí solo lo mínimo para armar el comando.
 */
public record VehiculoRequest(
        @NotNull Long tipoVehiculoId,
        @NotBlank String placa,
        Integer numeroUnidad,
        String color,
        String marca,
        String modelo,
        Integer anio,
        String chasis,
        String motor,
        Integer cilindraje
) {
}

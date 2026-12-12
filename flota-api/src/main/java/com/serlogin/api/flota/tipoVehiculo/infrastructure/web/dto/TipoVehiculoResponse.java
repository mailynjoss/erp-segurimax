package com.serlogin.api.flota.tipoVehiculo.infrastructure.web.dto;

import com.serlogin.api.flota.tipoVehiculo.domain.TipoVehiculo;

import java.util.Locale;

/** Lo que la API entrega de un tipo de vehículo del catálogo. La categoría sale en minúscula, como en el DDL. */
public record TipoVehiculoResponse(
        Long id,
        String codigo,
        String nombre,
        String categoria,
        boolean activo
) {

    public static TipoVehiculoResponse fromDomain(TipoVehiculo tipo) {
        return new TipoVehiculoResponse(
                tipo.getTipoVehiculoId(),
                tipo.getCodigo(),
                tipo.getNombre(),
                tipo.getCategoria().name().toLowerCase(Locale.ROOT),
                tipo.isActive()
        );
    }
}

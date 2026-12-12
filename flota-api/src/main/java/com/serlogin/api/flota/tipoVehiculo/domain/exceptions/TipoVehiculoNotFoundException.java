package com.serlogin.api.flota.tipoVehiculo.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.NotFoundException;

public class TipoVehiculoNotFoundException extends NotFoundException {

    //excepción no encontrado error 404
    private TipoVehiculoNotFoundException(String message) {
        super(message);
    }

    //busqueda por id
    public static TipoVehiculoNotFoundException byId(Long id) {
        return new TipoVehiculoNotFoundException("No existe un tipo de vehículo con id " + id);
    }

    // busqueda por codigo
    public static TipoVehiculoNotFoundException byCodigo(String codigo) {
        return new TipoVehiculoNotFoundException("No existe un tipo de vehículo con código '" + codigo + "'");
    }
}

package com.serlogin.api.flota.tipoVehiculo.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.ConflictException;

public class TipoVehiculoConflictException extends ConflictException {

    private TipoVehiculoConflictException(String message) {
        super(message);
    }

    //intento de registro de codigo duplicado
    public static TipoVehiculoConflictException codigoAlreadyRegistered(String codigo) {
        return new TipoVehiculoConflictException(
                "Ya existe un tipo de vehículo con código '" + codigo + "'");
    }
}

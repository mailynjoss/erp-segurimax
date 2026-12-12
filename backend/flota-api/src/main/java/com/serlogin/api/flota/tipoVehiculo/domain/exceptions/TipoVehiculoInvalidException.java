package com.serlogin.api.flota.tipoVehiculo.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

public class TipoVehiculoInvalidException extends ValidationException {

    private TipoVehiculoInvalidException(String message) {
        super(message);
    }

    public static TipoVehiculoInvalidException requiredField(String field) {
        return new TipoVehiculoInvalidException("El campo '" + field + "' es obligatorio");
    }

    public static TipoVehiculoInvalidException emptyField(String field) {
        return new TipoVehiculoInvalidException("El campo '" + field + "' no puede estar vacío");
    }

    public static TipoVehiculoInvalidException invalidId(Object value) {
        return new TipoVehiculoInvalidException(
                "El id debe ser mayor que 0; valor recibido: " + value);
    }

    public static TipoVehiculoInvalidException alreadyActive() {
        return new TipoVehiculoInvalidException("El tipo de vehículo ya está activo");
    }

    public static TipoVehiculoInvalidException notActive() {
        return new TipoVehiculoInvalidException("Solo un tipo de vehículo activo puede desactivarse");
    }
}
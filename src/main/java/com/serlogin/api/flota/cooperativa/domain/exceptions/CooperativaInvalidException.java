package com.serlogin.api.flota.cooperativa.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

public class CooperativaInvalidException extends ValidationException {

    private CooperativaInvalidException(String message) {
        super(message);
    }

    public static CooperativaInvalidException requiredField(String field) {
        return new CooperativaInvalidException("El campo '" + field + "' es obligatorio");
    }

    public static CooperativaInvalidException invalidId(Object value) {
        return new CooperativaInvalidException("El id de la cooperativa debe ser mayor que 0; valor recibido: " + value);
    }

    public static CooperativaInvalidException estadoDesconocido(String codigo) {
        return new CooperativaInvalidException("Estado de cooperativa desconocido: '" + codigo + "'");
    }
}

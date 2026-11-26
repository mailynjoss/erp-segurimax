package com.serlogin.api.flota.cooperativa.domain.exceptions;

import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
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

    public static CooperativaInvalidException yaEstaEn(Cooperativa.Estado estado) {
        return new CooperativaInvalidException("La cooperativa ya está " + estado.codigo());
    }

    public static CooperativaInvalidException dadaDeBaja(String nombre) {
        return new CooperativaInvalidException("La cooperativa " + nombre + " está dada de baja y no admite cambios");
    }

    public static CooperativaInvalidException estadoDesconocido(String codigo) {
        return new CooperativaInvalidException("Estado de cooperativa desconocido: '" + codigo + "'");
    }
}

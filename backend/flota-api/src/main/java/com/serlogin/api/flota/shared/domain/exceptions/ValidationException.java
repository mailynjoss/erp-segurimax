package com.serlogin.api.flota.shared.domain.exceptions;

public class ValidationException extends DomainException {
    public ValidationException(String message) {
        super(message);
    }

    public static ValidationException required(String field) {
        return new ValidationException("El campo " + field + " es obligatorio");
    }

    public static ValidationException empty(String field){
        return new ValidationException("El campo " + field + " no puede estar vacío");
    }

    public static ValidationException invalid(String field, Object value){
        return new ValidationException("El valor de " + field + "no es válido " + value);
    }
}

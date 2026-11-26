package com.serlogin.api.flota.shared.domain.exceptions;

/** Quien llama está identificado pero no tiene permiso para esta acción (p. ej. solo SERLOGIN puede hacerla). */
public class ForbiddenException extends DomainException {

    public ForbiddenException(String message) {
        super(message);
    }

    public static ForbiddenException soloPlataforma(String accion) {
        return new ForbiddenException("Solo SERLOGIN puede " + accion);
    }
}

package com.serlogin.api.flota.shared.domain.exceptions;

/** Quien llama no está identificado: no se sabe de qué cooperativa es. */
public class UnauthorizedException extends DomainException {

    public UnauthorizedException(String message) {
        super(message);
    }
}

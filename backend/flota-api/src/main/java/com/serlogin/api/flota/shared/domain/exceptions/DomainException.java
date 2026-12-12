package com.serlogin.api.flota.shared.domain.exceptions;

//clase abstracta para no crear clases sueltas
public abstract class DomainException extends RuntimeException {
    // solo lo usa clases hijas
    protected DomainException(String message) {
        super(message);
    }
}

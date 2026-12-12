package com.serlogin.api.flota.agencia.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.ConflictException;

public class AgenciaConflictException extends ConflictException {

    private AgenciaConflictException(String message) {
        super(message);
    }

    // El nombre es único dentro de la cooperativa (uq_flota_agencia_nombre).
    public static AgenciaConflictException nombreAlreadyRegistered(String nombre) {
        return new AgenciaConflictException("Ya existe una agencia con el nombre '" + nombre + "' en su cooperativa");
    }
}

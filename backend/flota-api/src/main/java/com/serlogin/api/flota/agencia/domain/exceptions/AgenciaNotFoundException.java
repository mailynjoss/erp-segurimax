package com.serlogin.api.flota.agencia.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.NotFoundException;

public class AgenciaNotFoundException extends NotFoundException {

    private AgenciaNotFoundException(String message) {
        super(message);
    }

    // Igual si no existe que si es de otra cooperativa: no se distingue.
    public static AgenciaNotFoundException byId(Long id) {
        return new AgenciaNotFoundException("No existe una agencia con id " + id);
    }
}

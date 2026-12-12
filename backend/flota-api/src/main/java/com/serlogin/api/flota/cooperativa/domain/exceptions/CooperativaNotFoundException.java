package com.serlogin.api.flota.cooperativa.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.NotFoundException;

public class CooperativaNotFoundException extends NotFoundException {

    private CooperativaNotFoundException(String message) {
        super(message);
    }

    // Igual si no existe que si el contexto no la ve: no se distingue.
    public static CooperativaNotFoundException byId(long id) {
        return new CooperativaNotFoundException("No existe una cooperativa con id " + id);
    }
}

package com.serlogin.api.flota.trasladoVehiculo.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.NotFoundException;

public class TrasladoNotFoundException extends NotFoundException {

    private TrasladoNotFoundException(String message) {
        super(message);
    }

    // Igual si no existe que si es de otra cooperativa: no se distingue.
    public static TrasladoNotFoundException byId(long trasladoId) {
        return new TrasladoNotFoundException("No existe un traslado con id " + trasladoId);
    }
}

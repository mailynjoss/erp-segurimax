package com.serlogin.api.flota.vehiculo.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.NotFoundException;

public class VehiculoNotFoundException extends NotFoundException {

    private VehiculoNotFoundException(String message) {
        super(message);
    }

    // Igual si no existe que si es de otra cooperativa: no se distingue.
    public static VehiculoNotFoundException byId(Long id) {
        return new VehiculoNotFoundException("No existe un vehículo con id " + id);
    }
}

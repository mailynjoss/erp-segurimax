package com.serlogin.api.flota.vehiculo.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.ConflictException;

public class VehiculoConflictException extends ConflictException {

    private VehiculoConflictException(String message) {
        super(message);
    }

    // La placa es única en todo el sistema (es de la moto, no de la cooperativa).
    // El mensaje no dice en qué organización está: no se filtra la existencia ajena.
    public static VehiculoConflictException placaAlreadyRegistered(String placa) {
        return new VehiculoConflictException("La placa " + placa + " ya está registrada");
    }

    // Una regla de los triggers de la base rechazó el cambio (p. ej. dar de baja con una asignación vigente).
    public static VehiculoConflictException reglaDeLaBase(String mensaje) {
        return new VehiculoConflictException(mensaje);
    }
}

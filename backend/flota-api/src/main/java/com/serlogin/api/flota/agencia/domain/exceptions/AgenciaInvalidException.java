package com.serlogin.api.flota.agencia.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

public class AgenciaInvalidException extends ValidationException {

    private AgenciaInvalidException(String message) {
        super(message);
    }

    public static AgenciaInvalidException requiredField(String field) {
        return new AgenciaInvalidException("El campo '" + field + "' es obligatorio");
    }

    public static AgenciaInvalidException invalidId(String field, Object value) {
        return new AgenciaInvalidException(
                "El campo '" + field + "' debe ser mayor que 0; valor recibido: " + value);
    }

    public static AgenciaInvalidException coordenadasIncompletas() {
        return new AgenciaInvalidException("La latitud y la longitud van juntas: indique las dos o ninguna");
    }

    public static AgenciaInvalidException latitudFueraDeRango(double valor) {
        return new AgenciaInvalidException("La latitud debe estar entre -90 y 90; valor recibido: " + valor);
    }

    public static AgenciaInvalidException longitudFueraDeRango(double valor) {
        return new AgenciaInvalidException("La longitud debe estar entre -180 y 180; valor recibido: " + valor);
    }

    // Lo que rechaza un trigger de la base (p. ej. "las agencias son de una cooperativa cliente").
    public static AgenciaInvalidException reglaDeLaBase(String mensaje) {
        return new AgenciaInvalidException(mensaje);
    }

    public static AgenciaInvalidException alreadyActive() {
        return new AgenciaInvalidException("La agencia ya está activa");
    }

    public static AgenciaInvalidException notActive() {
        return new AgenciaInvalidException("Solo una agencia activa puede desactivarse");
    }
}

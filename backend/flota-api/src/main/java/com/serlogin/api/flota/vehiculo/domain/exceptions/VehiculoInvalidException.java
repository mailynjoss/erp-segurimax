package com.serlogin.api.flota.vehiculo.domain.exceptions;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

public class VehiculoInvalidException extends ValidationException {

    private VehiculoInvalidException(String message) {
        super(message);
    }

    public static VehiculoInvalidException requiredField(String field) {
        return new VehiculoInvalidException("El campo '" + field + "' es obligatorio");
    }

    public static VehiculoInvalidException invalidId(Object value) {
        return new VehiculoInvalidException("El id debe ser mayor que 0; valor recibido: " + value);
    }

    public static VehiculoInvalidException anioFueraDeRango(int minimo, int maximo) {
        return new VehiculoInvalidException("El año debe estar entre " + minimo + " y " + maximo);
    }

    public static VehiculoInvalidException cilindrajeInvalido() {
        return new VehiculoInvalidException("El cilindraje debe ser mayor a 0");
    }

    public static VehiculoInvalidException kmNegativo(int km) {
        return new VehiculoInvalidException("El kilometraje no puede ser negativo; valor recibido: " + km);
    }

    public static VehiculoInvalidException kmNoPuedeBajar(String placa, int actual, int nuevo) {
        return new VehiculoInvalidException(
                "El kilometraje del vehículo " + placa + " no puede bajar de " + actual + " a " + nuevo);
    }

    public static VehiculoInvalidException dadoDeBaja(String placa) {
        return new VehiculoInvalidException("El vehículo " + placa + " está dado de baja y no admite cambios");
    }

    public static VehiculoInvalidException mismoEstado(EstadoVehiculo estado) {
        return new VehiculoInvalidException("El vehículo ya está en estado " + estado);
    }

    public static VehiculoInvalidException bajaSoloConDarDeBaja() {
        return new VehiculoInvalidException("La baja se registra con darDeBaja, no cambiando el estado");
    }

    public static VehiculoInvalidException bajaInconsistente() {
        return new VehiculoInvalidException("Un vehículo está de baja si y solo si tiene fecha de baja");
    }

    public static VehiculoInvalidException tipoInactivo(String codigo) {
        return new VehiculoInvalidException(
                "El tipo de vehículo '" + codigo + "' está inactivo y no admite vehículos nuevos");
    }
}

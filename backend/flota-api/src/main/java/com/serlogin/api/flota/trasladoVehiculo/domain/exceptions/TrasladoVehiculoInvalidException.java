package com.serlogin.api.flota.trasladoVehiculo.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

import java.time.LocalDate;

public class TrasladoVehiculoInvalidException extends ValidationException {

  private TrasladoVehiculoInvalidException(String message) {
    super(message);
  }

  public static TrasladoVehiculoInvalidException requiredField(String field) {
    return new TrasladoVehiculoInvalidException("El campo '" + field + "' es obligatorio");
  }

  public static TrasladoVehiculoInvalidException invalidId(String field, Object value) {
    return new TrasladoVehiculoInvalidException(
            "El campo '" + field + "' debe ser mayor que 0; valor recibido: " + value);
  }

  public static TrasladoVehiculoInvalidException origenYDestinoIguales(long orgId) {
    return new TrasladoVehiculoInvalidException(
            "El origen y el destino del traslado deben ser distintos; ambos son " + orgId);
  }

  public static TrasladoVehiculoInvalidException kmNegativo(int km) {
    return new TrasladoVehiculoInvalidException(
            "El kilometraje del traslado no puede ser negativo; valor recibido: " + km);
  }

  public static TrasladoVehiculoInvalidException fechaFutura(LocalDate fecha) {
    return new TrasladoVehiculoInvalidException("La fecha efectiva no puede ser futura; valor recibido: " + fecha);
  }

  // Lo que rechaza la función de la base (p. ej. "el vehículo tiene una orden de trabajo abierta").
  public static TrasladoVehiculoInvalidException reglaDeLaBase(String mensaje) {
    return new TrasladoVehiculoInvalidException(mensaje);
  }
}

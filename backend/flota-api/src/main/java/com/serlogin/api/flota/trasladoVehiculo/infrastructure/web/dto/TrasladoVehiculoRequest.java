package com.serlogin.api.flota.trasladoVehiculo.infrastructure.web.dto;

import java.time.LocalDate;

/** Lo que se envía para trasladar una moto. Sin fecha, es de hoy. El vehículo y el destino son obligatorios. */
public record TrasladoVehiculoRequest(
        Long vehiculoId,
        Long cooperativaDestinoId,
        LocalDate fechaEfectiva,
        String motivo
) {
}

package com.serlogin.api.flota.trasladoVehiculo.application.in.command;

import com.serlogin.api.flota.shared.application.Contexto;

import java.time.LocalDate;

public record TrasladarVehiculoCommand(
        Contexto contexto,
        long  vehiculoId,
        long cooperativaDestinoId,
        LocalDate fechaEfectiva,
        String motivo
) {
}

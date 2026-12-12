package com.serlogin.api.flota.tipoVehiculo.application.in.command;


public record RegisterTipoVehiculoCommand(
        String codigo,
        String nombre,
        String categoria
) {

}

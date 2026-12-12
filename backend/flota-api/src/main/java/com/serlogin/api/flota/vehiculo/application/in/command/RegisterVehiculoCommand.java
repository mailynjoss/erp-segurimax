package com.serlogin.api.flota.vehiculo.application.in.command;

import com.serlogin.api.flota.shared.application.Contexto;

/** La cooperativa del vehículo nuevo es la del contexto, no un dato del comando. */
public record RegisterVehiculoCommand(
        Contexto contexto,
        long tipoVehiculoId,
        String placa,
        Integer numeroUnidad,
        String color,
        String marca,
        String modelo,
        Integer anio,
        String chasis,
        String motor,
        Integer cilindraje
) {
}

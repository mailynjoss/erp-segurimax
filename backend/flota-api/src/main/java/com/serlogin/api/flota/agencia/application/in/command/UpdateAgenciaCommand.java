package com.serlogin.api.flota.agencia.application.in.command;

import com.serlogin.api.flota.shared.application.Contexto;

/** Reemplaza los datos descriptivos: lo que no se envía queda vacío. La cooperativa y el estado no cambian. */
public record UpdateAgenciaCommand(
        Contexto contexto,
        long agenciaId,
        String nombre,
        String direccion,
        String ciudad,
        String provincia,
        Double lat,
        Double lon
) {
}

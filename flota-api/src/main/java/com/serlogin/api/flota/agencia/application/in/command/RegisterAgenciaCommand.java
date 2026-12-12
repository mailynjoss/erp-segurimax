package com.serlogin.api.flota.agencia.application.in.command;

import com.serlogin.api.flota.shared.application.Contexto;

/**
 * La agencia nace en la cooperativa del contexto. SERLOGIN no es una cooperativa: tiene que indicar en cuál
 * de sus cooperativas cliente se crea (orgIdDestino, obligatorio para él); para una cooperativa se ignora.
 */
public record RegisterAgenciaCommand(
        Contexto contexto,
        Long orgIdDestino,
        String nombre,
        String direccion,
        String ciudad,
        String provincia,
        Double lat,
        Double lon
) {
}

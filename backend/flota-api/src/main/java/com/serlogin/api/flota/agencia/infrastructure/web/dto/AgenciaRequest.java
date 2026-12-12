package com.serlogin.api.flota.agencia.infrastructure.web.dto;

/**
 * Lo que recibe el alta y la actualización de una agencia. cooperativaId solo lo usa SERLOGIN al crear (en qué
 * cooperativa); para una cooperativa se ignora, y al actualizar no cambia nada. Las validaciones las hace el dominio.
 */
public record AgenciaRequest(
        Long cooperativaId,
        String nombre,
        String direccion,
        String ciudad,
        String provincia,
        Double lat,
        Double lon
) {
}

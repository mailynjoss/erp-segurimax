package com.serlogin.api.flota.agencia.infrastructure.web.dto;

import com.serlogin.api.flota.agencia.domain.Agencia;

/** Lo que la API entrega de una agencia. cooperativaId es la cooperativa dueña (el org_id). */
public record AgenciaResponse(
        Long id,
        long cooperativaId,
        String nombre,
        String direccion,
        String ciudad,
        String provincia,
        Double lat,
        Double lon,
        boolean activo
) {

    public static AgenciaResponse fromDomain(Agencia a) {
        return new AgenciaResponse(a.getAgenciaId(), a.getOrgId(), a.getNombre(), a.getDireccion(), a.getCiudad(),
                a.getProvincia(), a.getLat(), a.getLon(), a.isActivo());
    }
}

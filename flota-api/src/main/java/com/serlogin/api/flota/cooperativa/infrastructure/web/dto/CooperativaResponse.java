package com.serlogin.api.flota.cooperativa.infrastructure.web.dto;

import com.serlogin.api.flota.cooperativa.domain.Cooperativa;

/** Lo que la API entrega de una cooperativa. El id es el org_id; el estado sale en minúscula, como en el DDL. */
public record CooperativaResponse(
        Long id,
        String slug,
        String nombre,
        String estado,
        boolean activa
) {

    public static CooperativaResponse fromDomain(Cooperativa c) {
        return new CooperativaResponse(c.getOrgId(), c.getSlug(), c.getNombre(), c.getEstado().codigo(), c.isActiva());
    }
}

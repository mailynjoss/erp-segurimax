package com.serlogin.api.flota.cooperativa.domain.exceptions;

import com.serlogin.api.flota.shared.domain.exceptions.ConflictException;

public class CooperativaConflictException extends ConflictException {

    private CooperativaConflictException(String message) {
        super(message);
    }

    // El org_id es la clave de la réplica (el mismo que en central).
    public static CooperativaConflictException orgIdAlreadyRegistered(long orgId) {
        return new CooperativaConflictException("Ya hay una organización registrada con el id " + orgId);
    }

    // El slug es único entre las cooperativas que no están de baja (uq_registry_org_slug).
    public static CooperativaConflictException slugAlreadyRegistered(String slug) {
        return new CooperativaConflictException("Ya existe una cooperativa con el slug '" + slug + "'");
    }
}

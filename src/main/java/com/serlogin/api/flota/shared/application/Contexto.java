package com.serlogin.api.flota.shared.application;

/**
 * Quién actúa y en nombre de qué cooperativa (tenant). Sale de la autenticación, nunca del cuerpo de la
 * petición. La base lo aplica con RLS (app.org_id); los adaptadores en memoria lo imitan.
 * SERLOGIN (plataforma) ve todas las cooperativas.
 */
public record Contexto(long orgId, boolean plataforma) {

    public Contexto {
        if (orgId <= 0) {
            throw new IllegalArgumentException("La organización del contexto debe ser mayor que 0");
        }
    }

    public static Contexto cooperativa(long orgId) {
        return new Contexto(orgId, false);
    }

    public static Contexto plataforma(long orgId) {
        return new Contexto(orgId, true);
    }

    /** ¿Puede este contexto ver un registro de esa organización? */
    public boolean puedeVer(long orgIdDelRegistro) {
        return plataforma || orgId == orgIdDelRegistro;
    }
}

package com.serlogin.api.flota.shared.application;

/**
 * Quién actúa y en nombre de qué cooperativa (tenant). Sale de la autenticación, nunca del cuerpo de la
 * petición. La base lo aplica con RLS (app.org_id y app.usuario_id); los adaptadores en memoria lo imitan.
 * SERLOGIN (plataforma) ve todas las cooperativas. El usuario es opcional y solo sirve para la auditoría.
 */
public record Contexto(long orgId, boolean plataforma, Long usuarioId) {

    public Contexto {
        if (orgId <= 0) {
            throw new IllegalArgumentException("La organización del contexto debe ser mayor que 0");
        }
        if (usuarioId != null && usuarioId <= 0) {
            throw new IllegalArgumentException("El usuario del contexto debe ser mayor que 0");
        }
    }

    public static Contexto cooperativa(long orgId) {
        return new Contexto(orgId, false, null);
    }

    public static Contexto cooperativa(long orgId, Long usuarioId) {
        return new Contexto(orgId, false, usuarioId);
    }

    public static Contexto plataforma(long orgId) {
        return new Contexto(orgId, true, null);
    }

    public static Contexto plataforma(long orgId, Long usuarioId) {
        return new Contexto(orgId, true, usuarioId);
    }

    /** ¿Puede este contexto ver un registro de esa organización? */
    public boolean puedeVer(long orgIdDelRegistro) {
        return plataforma || orgId == orgIdDelRegistro;
    }
}

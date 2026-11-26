package com.serlogin.api.flota.shared.application;

import com.serlogin.api.flota.shared.domain.exceptions.ForbiddenException;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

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

    /** Lanza ForbiddenException (403) si quien actúa no es SERLOGIN. Ej.: exigirPlataforma("registrar una cooperativa"). */
    public void exigirPlataforma(String accion) {
        if (!plataforma) {
            throw ForbiddenException.soloPlataforma(accion);
        }
    }

    /**
     * Cooperativa sobre la que se actúa al crear o al listar los registros de una cooperativa. Una cooperativa
     * actúa solo sobre la suya: cualquier otro valor se ignora. SERLOGIN no es una cooperativa y da el servicio
     * a varias (Calceta, Chone, 15 de Abril…): tiene que indicar cuál, y si no lo hace se rechaza. Que el valor
     * sea válido y que la cooperativa exista lo comprueban el dominio y la base.
     */
    public long orgObjetivo(Long solicitada) {
        if (!plataforma) {
            return orgId;
        }
        if (solicitada == null) {
            throw ValidationException.required("cooperativa de destino");
        }
        return solicitada;
    }
}

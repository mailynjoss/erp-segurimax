package com.serlogin.api.flota.cooperativa.application.in.command;

import com.serlogin.api.flota.shared.application.Contexto;

/**
 * Registra en el ERP la réplica de una cooperativa que ya nació en central: orgId es el que central le dio.
 * Solo SERLOGIN (plataforma) puede hacerlo.
 */
public record RegisterCooperativaCommand(
        Contexto contexto,
        long orgId,
        String slug,
        String nombre
) {
}

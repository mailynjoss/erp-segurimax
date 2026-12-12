package com.serlogin.api.flota.cooperativa.application.in;

import com.serlogin.api.flota.cooperativa.application.in.command.RegisterCooperativaCommand;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.List;

public interface ManageCooperativaUseCase {

    /** Solo SERLOGIN. */
    Cooperativa register(RegisterCooperativaCommand command);

    Cooperativa getById(Contexto contexto, long orgId);

    /** Sin las suspendidas por defecto; las dadas de baja nunca salen. */
    List<Cooperativa> list(Contexto contexto, boolean incluirInactivas);

    /** Solo SERLOGIN. Activa → suspendida. */
    Cooperativa suspend(Contexto contexto, long orgId);

    /** Solo SERLOGIN. Suspendida → activa. */
    Cooperativa reactivate(Contexto contexto, long orgId);

    /** Solo SERLOGIN. Definitiva: libera el slug. */
    Cooperativa darDeBaja(Contexto contexto, long orgId);
}

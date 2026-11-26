package com.serlogin.api.flota.cooperativa.application.in;

import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.List;

public interface ConsultCooperativaUseCase {

    Cooperativa getById(Contexto contexto, long orgId);

    /** Sin las suspendidas ni dadas de baja por defecto. */
    List<Cooperativa> list(Contexto contexto, boolean incluirInactivas);
}

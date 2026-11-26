package com.serlogin.api.flota.cooperativa.application;

import com.serlogin.api.flota.cooperativa.application.in.ConsultCooperativaUseCase;
import com.serlogin.api.flota.cooperativa.application.out.CooperativaRepositoryPort;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaNotFoundException;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.List;

public class CooperativaService implements ConsultCooperativaUseCase {

    private final CooperativaRepositoryPort cooperativas;

    public CooperativaService(CooperativaRepositoryPort cooperativas) {
        this.cooperativas = cooperativas;
    }

    @Override
    public Cooperativa getById(Contexto contexto, long orgId) {
        return cooperativas.findById(contexto, orgId)
                .orElseThrow(() -> CooperativaNotFoundException.byId(orgId));
    }

    @Override
    public List<Cooperativa> list(Contexto contexto, boolean incluirInactivas) {
        return cooperativas.findAll(contexto, incluirInactivas);
    }
}

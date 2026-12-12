package com.serlogin.api.flota.cooperativa.application;

import com.serlogin.api.flota.cooperativa.application.in.ManageCooperativaUseCase;
import com.serlogin.api.flota.cooperativa.application.in.command.RegisterCooperativaCommand;
import com.serlogin.api.flota.cooperativa.application.out.CooperativaRepositoryPort;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaNotFoundException;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.List;

public class CooperativaService implements ManageCooperativaUseCase {

    private final CooperativaRepositoryPort cooperativas;

    public CooperativaService(CooperativaRepositoryPort cooperativas) {
        this.cooperativas = cooperativas;
    }

    @Override
    public Cooperativa register(RegisterCooperativaCommand c) {
        c.contexto().exigirPlataforma("registrar una cooperativa");
        Cooperativa nueva = Cooperativa.registrar(c.orgId(), c.slug(), c.nombre());
        // El org_id o el slug repetidos los rechaza el repositorio al guardar.
        return cooperativas.add(c.contexto(), nueva);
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

    @Override
    public Cooperativa suspend(Contexto contexto, long orgId) {
        contexto.exigirPlataforma("suspender una cooperativa");
        return cooperativas.update(contexto, getById(contexto, orgId).suspender());
    }

    @Override
    public Cooperativa reactivate(Contexto contexto, long orgId) {
        contexto.exigirPlataforma("reactivar una cooperativa");
        return cooperativas.update(contexto, getById(contexto, orgId).reactivar());
    }

    @Override
    public Cooperativa darDeBaja(Contexto contexto, long orgId) {
        contexto.exigirPlataforma("dar de baja una cooperativa");
        return cooperativas.update(contexto, getById(contexto, orgId).darDeBaja());
    }
}

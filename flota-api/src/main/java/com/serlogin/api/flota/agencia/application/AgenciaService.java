package com.serlogin.api.flota.agencia.application;

import com.serlogin.api.flota.agencia.application.in.ManageAgenciaUseCase;
import com.serlogin.api.flota.agencia.application.in.command.RegisterAgenciaCommand;
import com.serlogin.api.flota.agencia.application.in.command.UpdateAgenciaCommand;
import com.serlogin.api.flota.agencia.application.out.AgenciaRepositoryPort;
import com.serlogin.api.flota.agencia.domain.Agencia;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaNotFoundException;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.List;

public class AgenciaService implements ManageAgenciaUseCase {

    private final AgenciaRepositoryPort agencias;

    public AgenciaService(AgenciaRepositoryPort agencias) {
        this.agencias = agencias;
    }

    @Override
    public Agencia register(RegisterAgenciaCommand c) {
        long orgId = c.contexto().orgObjetivo(c.orgIdDestino());
        Agencia nueva = Agencia.registrar(orgId, c.nombre(), c.direccion(), c.ciudad(),
                c.provincia(), c.lat(), c.lon());
        // El nombre repetido en la cooperativa lo rechaza el repositorio al guardar.
        return agencias.save(c.contexto(), nueva);
    }

    @Override
    public Agencia getById(Contexto contexto, long agenciaId) {
        return agencias.findById(contexto, agenciaId)
                .orElseThrow(() -> AgenciaNotFoundException.byId(agenciaId));
    }

    @Override
    public List<Agencia> list(Contexto contexto, Long orgId, boolean incluirInactivas) {
        return agencias.findAll(contexto, contexto.orgObjetivo(orgId), incluirInactivas);
    }

    @Override
    public Agencia update(UpdateAgenciaCommand c) {
        Agencia actual = getById(c.contexto(), c.agenciaId());
        return agencias.save(c.contexto(),
                actual.actualizarDatos(c.nombre(), c.direccion(), c.ciudad(), c.provincia(), c.lat(), c.lon()));
    }

    @Override
    public Agencia activate(Contexto contexto, long agenciaId) {
        return agencias.save(contexto, getById(contexto, agenciaId).activate());
    }

    @Override
    public Agencia deactivate(Contexto contexto, long agenciaId) {
        return agencias.save(contexto, getById(contexto, agenciaId).deactivate());
    }


    
}

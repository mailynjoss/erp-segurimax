package com.serlogin.api.flota.agencia.application.in;

import com.serlogin.api.flota.agencia.application.in.command.RegisterAgenciaCommand;
import com.serlogin.api.flota.agencia.application.in.command.UpdateAgenciaCommand;
import com.serlogin.api.flota.agencia.domain.Agencia;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.List;

public interface ManageAgenciaUseCase {

    Agencia register(RegisterAgenciaCommand command);

    Agencia getById(Contexto contexto, long agenciaId);

    /**
     * Las agencias de UNA cooperativa. Una cooperativa lista solo las suyas (orgId se ignora); SERLOGIN debe
     * indicar la cooperativa. Sin las inactivas por defecto.
     */
    List<Agencia> list(Contexto contexto, Long orgId, boolean incluirInactivas);

    Agencia update(UpdateAgenciaCommand command);

    Agencia activate(Contexto contexto, long agenciaId);

    Agencia deactivate(Contexto contexto, long agenciaId);
}

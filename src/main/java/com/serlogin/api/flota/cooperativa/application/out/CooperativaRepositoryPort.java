package com.serlogin.api.flota.cooperativa.application.out;

import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.List;
import java.util.Optional;

/** Solo lectura: la réplica de organizaciones la escribe SERLOGIN al sincronizar desde central. */
public interface CooperativaRepositoryPort {

    /** Vacío si no existe, si no es una cooperativa cliente o si el contexto no la ve (no se distingue). */
    Optional<Cooperativa> findById(Contexto contexto, long orgId);

    /**
     * Las cooperativas cliente que el contexto puede ver, por nombre: SERLOGIN ve todas; una cooperativa, solo
     * la suya. No incluye a SERLOGIN ni a las demás organizaciones que no son clientes. Sin las suspendidas ni
     * dadas de baja, salvo que se pidan.
     */
    List<Cooperativa> findAll(Contexto contexto, boolean incluirInactivas);
}

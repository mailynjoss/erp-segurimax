package com.serlogin.api.flota.cooperativa.application.out;

import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.List;
import java.util.Optional;

/** La réplica de cooperativas (registry.organizacion): solo la escribe SERLOGIN; todos la leen según su contexto. */
public interface CooperativaRepositoryPort {

    /**
     * Registra una cooperativa nueva con el org_id que le dio central. Lanza CooperativaConflictException si ese
     * org_id ya existe o si el slug ya lo tiene otra cooperativa que no esté de baja (la autoridad es la base).
     */
    Cooperativa add(Contexto contexto, Cooperativa cooperativa);

    /**
     * Guarda el estado nuevo de una cooperativa existente (la baja queda con su fecha). Lanza
     * CooperativaNotFoundException si el contexto no la ve o ya está de baja.
     */
    Cooperativa update(Contexto contexto, Cooperativa cooperativa);

    /** Vacío si no existe, si no es una cooperativa cliente, si está de baja o si el contexto no la ve. */
    Optional<Cooperativa> findById(Contexto contexto, long orgId);

    /**
     * Las cooperativas cliente que el contexto puede ver, por nombre: SERLOGIN ve todas y una cooperativa solo la
     * suya. No incluye a SERLOGIN, a las demás organizaciones que no son clientes ni a las dadas de baja. Sin las
     * suspendidas, salvo que se pidan.
     */
    List<Cooperativa> findAll(Contexto contexto, boolean incluirInactivas);
}

package com.serlogin.api.flota.agencia.application.out;

import com.serlogin.api.flota.agencia.domain.Agencia;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.List;
import java.util.Optional;

public interface AgenciaRepositoryPort {

    /**
     * Inserta si la agencia no tiene id; actualiza si lo tiene. Devuelve la agencia guardada, con su id.
     * Lanza AgenciaConflictException si el nombre ya lo tiene otra agencia de la cooperativa (también una
     * inactiva), al registrar o al cambiar el nombre: la autoridad es el índice único de la base.
     * Lanza AgenciaNotFoundException si se actualiza una agencia que el contexto no ve.
     */
    Agencia save(Contexto contexto, Agencia agencia);

    /** Vacío si no existe o si es de otra cooperativa (no se distingue). */
    Optional<Agencia> findById(Contexto contexto, long agenciaId);

    /**
     * Las agencias de esa cooperativa, por id, si el contexto puede verla (si no, la lista sale vacía).
     * Sin las inactivas, salvo que se pidan.
     */
    List<Agencia> findAll(Contexto contexto, long orgId, boolean incluirInactivas);
}

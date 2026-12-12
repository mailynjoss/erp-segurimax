package com.serlogin.api.flota.agencia.infrastructure.memory;

import com.serlogin.api.flota.agencia.application.out.AgenciaRepositoryPort;
import com.serlogin.api.flota.agencia.domain.Agencia;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaConflictException;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaNotFoundException;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.TreeMap;
import java.util.concurrent.atomic.AtomicLong;

/**
 * Repositorio en memoria. Imita lo que hace la base: aislamiento por cooperativa (RLS) y nombre único
 * dentro de la cooperativa, contando también las agencias inactivas (uq_flota_agencia_nombre).
 * Es el que usan las pruebas de los casos de uso; el de Postgres debe cumplir las mismas pruebas.
 */
public class InMemoryAgenciaRepository implements AgenciaRepositoryPort {

    private final Map<Long, Agencia> almacen = new TreeMap<>();
    private final AtomicLong secuencia = new AtomicLong(0);

    @Override
    public synchronized Agencia save(Contexto contexto, Agencia agencia) {
        if (agencia.getAgenciaId() == null) {
            exigirNombreLibre(agencia, null);
            Agencia nueva = agencia.conId(secuencia.incrementAndGet());
            almacen.put(nueva.getAgenciaId(), nueva);
            return nueva;
        }
        Agencia existente = almacen.get(agencia.getAgenciaId());
        if (existente == null || !contexto.puedeVer(existente.getOrgId())) {
            throw AgenciaNotFoundException.byId(agencia.getAgenciaId());
        }
        exigirNombreLibre(agencia, agencia.getAgenciaId());
        almacen.put(agencia.getAgenciaId(), agencia);
        return agencia;
    }

    /** El nombre no puede tenerlo otra agencia de la misma cooperativa; la propia agencia no cuenta. */
    private void exigirNombreLibre(Agencia agencia, Long idPropio) {
        boolean enUso = almacen.values().stream()
                .anyMatch(a -> a.getOrgId() == agencia.getOrgId()
                        && a.getNombre().equals(agencia.getNombre())
                        && !a.getAgenciaId().equals(idPropio));
        if (enUso) {
            throw AgenciaConflictException.nombreAlreadyRegistered(agencia.getNombre());
        }
    }

    @Override
    public synchronized Optional<Agencia> findById(Contexto contexto, long agenciaId) {
        return Optional.ofNullable(almacen.get(agenciaId)).filter(a -> contexto.puedeVer(a.getOrgId()));
    }

    @Override
    public synchronized List<Agencia> findAll(Contexto contexto, long orgId, boolean incluirInactivas) {
        return almacen.values().stream()
                .filter(a -> a.getOrgId() == orgId)
                .filter(a -> contexto.puedeVer(a.getOrgId()))
                .filter(a -> incluirInactivas || a.isActivo())
                .sorted(Comparator.comparing(Agencia::getAgenciaId))
                .toList();
    }
}

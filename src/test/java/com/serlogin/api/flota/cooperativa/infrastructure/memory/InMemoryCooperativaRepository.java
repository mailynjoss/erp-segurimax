package com.serlogin.api.flota.cooperativa.infrastructure.memory;

import com.serlogin.api.flota.cooperativa.application.out.CooperativaRepositoryPort;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa.Estado;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaConflictException;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaNotFoundException;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.TreeMap;

/**
 * Repositorio en memoria de las cooperativas. Imita la base: SERLOGIN ve todas y una cooperativa solo la suya;
 * el org_id no se repite nunca y el slug no se repite entre las que no están de baja (sin distinguir mayúsculas,
 * como el CITEXT de la base); las dadas de baja se conservan pero ya no se ven (salen de la vista).
 */
public class InMemoryCooperativaRepository implements CooperativaRepositoryPort {

    private final Map<Long, Cooperativa> almacen = new TreeMap<>();

    /** Solo para preparar datos en las pruebas (hace de sincronización con central). */
    public synchronized void agregar(Cooperativa cooperativa) {
        almacen.put(cooperativa.getOrgId(), cooperativa);
    }

    @Override
    public synchronized Cooperativa add(Contexto contexto, Cooperativa cooperativa) {
        if (almacen.containsKey(cooperativa.getOrgId())) {
            throw CooperativaConflictException.orgIdAlreadyRegistered(cooperativa.getOrgId());
        }
        boolean slugEnUso = almacen.values().stream()
                .anyMatch(c -> c.getEstado() != Estado.BAJA && c.getSlug().equalsIgnoreCase(cooperativa.getSlug()));
        if (slugEnUso) {
            throw CooperativaConflictException.slugAlreadyRegistered(cooperativa.getSlug());
        }
        almacen.put(cooperativa.getOrgId(), cooperativa);
        return cooperativa;
    }

    @Override
    public synchronized Cooperativa update(Contexto contexto, Cooperativa cooperativa) {
        Cooperativa existente = almacen.get(cooperativa.getOrgId());
        if (existente == null || existente.getEstado() == Estado.BAJA || !contexto.puedeVer(existente.getOrgId())) {
            throw CooperativaNotFoundException.byId(cooperativa.getOrgId());
        }
        almacen.put(cooperativa.getOrgId(), cooperativa);
        return cooperativa;
    }

    @Override
    public synchronized Optional<Cooperativa> findById(Contexto contexto, long orgId) {
        return Optional.ofNullable(almacen.get(orgId))
                .filter(c -> c.getEstado() != Estado.BAJA)
                .filter(c -> contexto.puedeVer(c.getOrgId()));
    }

    @Override
    public synchronized List<Cooperativa> findAll(Contexto contexto, boolean incluirInactivas) {
        return almacen.values().stream()
                .filter(c -> c.getEstado() != Estado.BAJA)
                .filter(c -> contexto.puedeVer(c.getOrgId()))
                .filter(c -> incluirInactivas || c.isActiva())
                .sorted(Comparator.comparing(Cooperativa::getNombre, String.CASE_INSENSITIVE_ORDER))
                .toList();
    }
}

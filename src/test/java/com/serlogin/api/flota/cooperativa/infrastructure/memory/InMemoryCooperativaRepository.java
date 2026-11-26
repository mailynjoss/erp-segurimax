package com.serlogin.api.flota.cooperativa.infrastructure.memory;

import com.serlogin.api.flota.cooperativa.application.out.CooperativaRepositoryPort;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.shared.application.Contexto;

import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.TreeMap;

/**
 * Repositorio en memoria de la réplica de cooperativas. Imita la base: SERLOGIN ve todas y una cooperativa solo
 * la suya. La réplica la escribe la sincronización con central, no esta API: aquí se carga con agregar().
 */
public class InMemoryCooperativaRepository implements CooperativaRepositoryPort {

    private final Map<Long, Cooperativa> almacen = new TreeMap<>();

    /** Solo para preparar datos en las pruebas (hace de sincronización con central). */
    public synchronized void agregar(Cooperativa cooperativa) {
        almacen.put(cooperativa.getOrgId(), cooperativa);
    }

    @Override
    public synchronized Optional<Cooperativa> findById(Contexto contexto, long orgId) {
        return Optional.ofNullable(almacen.get(orgId)).filter(c -> contexto.puedeVer(c.getOrgId()));
    }

    @Override
    public synchronized List<Cooperativa> findAll(Contexto contexto, boolean incluirInactivas) {
        return almacen.values().stream()
                .filter(c -> contexto.puedeVer(c.getOrgId()))
                .filter(c -> incluirInactivas || c.isActiva())
                .sorted(Comparator.comparing(Cooperativa::getNombre, String.CASE_INSENSITIVE_ORDER))
                .toList();
    }
}

package com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa;

import com.serlogin.api.flota.cooperativa.application.out.CooperativaRepositoryPort;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.entity.CooperativaJpaEntity;
import com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.repository.CooperativaJpaRepository;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.infrastructure.jpa.ContextoJpa;
import jakarta.persistence.EntityManager;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Optional;

/**
 * Implementa el puerto de cooperativas con JPA, solo lectura: lee registry.v_cooperativa, que corre con los
 * permisos de quien consulta (SERLOGIN ve todas; una cooperativa, solo la suya). Cada operación es una
 * transacción que declara primero la cooperativa (app.org_id) para que la seguridad por fila filtre.
 */
@Component
public class CooperativaJpaAdapter implements CooperativaRepositoryPort {

    private final CooperativaJpaRepository repository;
    private final EntityManager entityManager;

    public CooperativaJpaAdapter(CooperativaJpaRepository repository, EntityManager entityManager) {
        this.repository = repository;
        this.entityManager = entityManager;
    }

    // Busca por id dentro de lo que el contexto puede ver.
    @Override
    @Transactional(readOnly = true)
    public Optional<Cooperativa> findById(Contexto contexto, long orgId) {
        ContextoJpa.declarar(entityManager, contexto);
        return repository.buscar(orgId, contexto.plataforma(), contexto.orgId()).map(this::toDomain);
    }

    // Lista lo que el contexto puede ver, por nombre, con o sin las suspendidas y dadas de baja.
    @Override
    @Transactional(readOnly = true)
    public List<Cooperativa> findAll(Contexto contexto, boolean incluirInactivas) {
        ContextoJpa.declarar(entityManager, contexto);
        return repository.listar(contexto.plataforma(), contexto.orgId(), incluirInactivas)
                .stream().map(this::toDomain).toList();
    }

    private Cooperativa toDomain(CooperativaJpaEntity e) {
        return Cooperativa.rehydrate(e.getOrgId(), e.getSlug(), e.getNombre(), Cooperativa.Estado.desdeCodigo(e.getEstado()));
    }
}

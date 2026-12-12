package com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa;

import com.serlogin.api.flota.cooperativa.application.out.CooperativaRepositoryPort;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaConflictException;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaNotFoundException;
import com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.entity.CooperativaJpaEntity;
import com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.entity.OrganizacionJpaEntity;
import com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.repository.CooperativaJpaRepository;
import com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.repository.OrganizacionJpaRepository;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.ForbiddenException;
import com.serlogin.api.flota.shared.infrastructure.jpa.ContextoJpa;
import jakarta.persistence.EntityManager;
import org.springframework.dao.DataAccessException;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.sql.SQLException;
import java.time.Clock;
import java.time.Instant;
import java.util.List;
import java.util.Optional;

/**
 * Implementa el puerto de cooperativas con JPA. Leer va por la vista registry.v_cooperativa (solo cooperativas
 * cliente que no están de baja, con los permisos de quien consulta); escribir va a la tabla
 * registry.organizacion, que solo admite la plataforma. Cada operación es una transacción que declara primero
 * la cooperativa (app.org_id) para que la seguridad por fila filtre.
 */
@Component
public class CooperativaJpaAdapter implements CooperativaRepositoryPort {

    private final CooperativaJpaRepository vista;
    private final OrganizacionJpaRepository tabla;
    private final EntityManager entityManager;
    private final Clock reloj;

    public CooperativaJpaAdapter(CooperativaJpaRepository vista, OrganizacionJpaRepository tabla,
                                 EntityManager entityManager, Clock reloj) {
        this.vista = vista;
        this.tabla = tabla;
        this.entityManager = entityManager;
        this.reloj = reloj;
    }

    // Registra una cooperativa nueva: siempre un INSERT (nunca pisa una existente).
    @Override
    @Transactional
    public Cooperativa add(Contexto contexto, Cooperativa cooperativa) {
        ContextoJpa.declarar(entityManager, contexto);
        try {
            tabla.saveAndFlush(OrganizacionJpaEntity.nuevaCooperativa(
                    cooperativa.getOrgId(), cooperativa.getSlug(), cooperativa.getNombre(),
                    cooperativa.getEstado().codigo()));
            return cooperativa;
        } catch (DataAccessException e) {
            throw traducir(e, cooperativa);
        }
    }

    // Guarda el estado nuevo; la baja lleva su fecha y libera el slug.
    @Override
    @Transactional
    public Cooperativa update(Contexto contexto, Cooperativa cooperativa) {
        ContextoJpa.declarar(entityManager, contexto);
        // Vacío: no existe, no es cooperativa, está de baja o el contexto no la ve.
        OrganizacionJpaEntity existente = tabla.buscarCooperativa(cooperativa.getOrgId())
                .orElseThrow(() -> CooperativaNotFoundException.byId(cooperativa.getOrgId()));
        Instant baja = cooperativa.getEstado() == Cooperativa.Estado.BAJA ? Instant.now(reloj) : null;
        existente.cambiarEstado(cooperativa.getEstado().codigo(), baja);
        try {
            tabla.saveAndFlush(existente);
            return cooperativa;
        } catch (DataAccessException e) {
            throw traducir(e, cooperativa);
        }
    }

    // Busca por id dentro de lo que el contexto puede ver.
    @Override
    @Transactional(readOnly = true)
    public Optional<Cooperativa> findById(Contexto contexto, long orgId) {
        ContextoJpa.declarar(entityManager, contexto);
        return vista.buscar(orgId, contexto.plataforma(), contexto.orgId()).map(this::toDomain);
    }

    // Lista lo que el contexto puede ver, por nombre, con o sin las suspendidas.
    @Override
    @Transactional(readOnly = true)
    public List<Cooperativa> findAll(Contexto contexto, boolean incluirInactivas) {
        ContextoJpa.declarar(entityManager, contexto);
        return vista.listar(contexto.plataforma(), contexto.orgId(), incluirInactivas)
                .stream().map(this::toDomain).toList();
    }

    private Cooperativa toDomain(CooperativaJpaEntity e) {
        return Cooperativa.rehydrate(e.getOrgId(), e.getSlug(), e.getNombre(), Cooperativa.Estado.desdeCodigo(e.getEstado()));
    }

    /**
     * Traduce lo que rechaza la base por su SQLState: 23505 es una unicidad (uq_registry_org_slug es el slug; la
     * otra es la clave del org_id) y 42501 es la seguridad por fila: solo la plataforma escribe la réplica.
     */
    private static RuntimeException traducir(DataAccessException e, Cooperativa cooperativa) {
        if (e.getMostSpecificCause() instanceof SQLException sql) {
            if ("23505".equals(sql.getSQLState())) {
                String mensaje = sql.getMessage() == null ? "" : sql.getMessage();
                return mensaje.contains("uq_registry_org_slug")
                        ? CooperativaConflictException.slugAlreadyRegistered(cooperativa.getSlug())
                        : CooperativaConflictException.orgIdAlreadyRegistered(cooperativa.getOrgId());
            }
            if ("42501".equals(sql.getSQLState())) {
                return ForbiddenException.soloPlataforma("escribir cooperativas");
            }
        }
        return e;
    }
}

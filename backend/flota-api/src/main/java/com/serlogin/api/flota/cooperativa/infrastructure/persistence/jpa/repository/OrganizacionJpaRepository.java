package com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.repository;

import com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.entity.OrganizacionJpaEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.Optional;

/** Para escribir. Siempre se llama dentro de la transacción del adaptador, que declara antes el contexto. */
public interface OrganizacionJpaRepository extends JpaRepository<OrganizacionJpaEntity, Long> {

    /** Una cooperativa cliente que no esté de baja (la baja es definitiva y ya no se modifica). */
    @Query("select o from OrganizacionJpaEntity o where o.orgId = :id and o.tipo = 'cliente' and o.deletedAt is null")
    Optional<OrganizacionJpaEntity> buscarCooperativa(@Param("id") long id);
}

package com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.repository;

import com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.entity.CooperativaJpaEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

/**
 * Las consultas filtran por org_id (salvo SERLOGIN) además de la seguridad por fila de la base: segunda barrera.
 * Siempre se llaman dentro de la transacción del adaptador, que declara antes la cooperativa.
 */
public interface CooperativaJpaRepository extends JpaRepository<CooperativaJpaEntity, Long> {

    @Query("select c from CooperativaJpaEntity c where c.orgId = :id and (:plataforma = true or c.orgId = :orgId)")
    Optional<CooperativaJpaEntity> buscar(@Param("id") long id,
                                          @Param("plataforma") boolean plataforma,
                                          @Param("orgId") long orgId);

    @Query("select c from CooperativaJpaEntity c where (:plataforma = true or c.orgId = :orgId) "
            + "and (:incluirInactivas = true or c.estado = 'activa') order by lower(c.nombre), c.orgId")
    List<CooperativaJpaEntity> listar(@Param("plataforma") boolean plataforma,
                                      @Param("orgId") long orgId,
                                      @Param("incluirInactivas") boolean incluirInactivas);
}

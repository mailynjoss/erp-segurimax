package com.serlogin.api.flota.agencia.infrastructure.persistence.jpa.repository;

import com.serlogin.api.flota.agencia.infrastructure.persistence.jpa.entity.AgenciaJpaEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

/**
 * Las consultas filtran por org_id (salvo SERLOGIN) además de la seguridad por fila de la base: segunda barrera.
 * Siempre se llaman dentro de la transacción del adaptador, que declara antes la cooperativa.
 */
public interface AgenciaJpaRepository extends JpaRepository<AgenciaJpaEntity, Long> {

    @Query("select a from AgenciaJpaEntity a where a.agenciaId = :id and (:plataforma = true or a.orgId = :contextoOrgId)")
    Optional<AgenciaJpaEntity> buscar(@Param("id") long id,
                                      @Param("plataforma") boolean plataforma,
                                      @Param("contextoOrgId") long contextoOrgId);

    /** Las agencias de UNA cooperativa, si el contexto puede verla. */
    @Query("select a from AgenciaJpaEntity a where a.orgId = :orgId "
            + "and (:plataforma = true or a.orgId = :contextoOrgId) "
            + "and (:incluirInactivas = true or a.activo = true) order by a.agenciaId")
    List<AgenciaJpaEntity> listar(@Param("orgId") long orgId,
                                  @Param("plataforma") boolean plataforma,
                                  @Param("contextoOrgId") long contextoOrgId,
                                  @Param("incluirInactivas") boolean incluirInactivas);
}

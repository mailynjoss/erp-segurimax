package com.serlogin.api.flota.vehiculo.infrastructure.persistence.jpa.repository;

import com.serlogin.api.flota.vehiculo.infrastructure.persistence.jpa.entity.VehiculoJpaEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

/**
 * Las consultas filtran por org_id (salvo SERLOGIN) además de la seguridad por fila de la base: segunda
 * barrera. Siempre se llaman dentro de la transacción del adaptador, que declara antes la cooperativa.
 */
public interface VehiculoJpaRepository extends JpaRepository<VehiculoJpaEntity, Long> {

    @Query("select v from VehiculoJpaEntity v where v.vehiculoId = :id and (:plataforma = true or v.orgId = :orgId)")
    Optional<VehiculoJpaEntity> buscar(@Param("id") long id,
                                       @Param("plataforma") boolean plataforma,
                                       @Param("orgId") long orgId);

    @Query("select v from VehiculoJpaEntity v where (:plataforma = true or v.orgId = :orgId) "
            + "and (:incluirBajas = true or v.deletedAt is null) order by v.vehiculoId")
    List<VehiculoJpaEntity> listar(@Param("plataforma") boolean plataforma,
                                   @Param("orgId") long orgId,
                                   @Param("incluirBajas") boolean incluirBajas);
}

package com.serlogin.api.flota.trasladoVehiculo.infrastructure.persistence.jpa.repository;

import com.serlogin.api.flota.trasladoVehiculo.infrastructure.persistence.jpa.entity.TrasladoVehiculoJpaEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

/**
 * Las consultas dejan ver el traslado a sus dos partes (origen y destino) y a SERLOGIN, además de la seguridad por
 * fila de la base: segunda barrera. Siempre se llaman dentro de la transacción del adaptador, que declara antes la
 * cooperativa.
 */
public interface TrasladoVehiculoJpaRepository extends JpaRepository<TrasladoVehiculoJpaEntity, Long> {

    @Query("select t from TrasladoVehiculoJpaEntity t where t.trasladoId = :id "
            + "and (:plataforma = true or t.orgOrigenId = :contextoOrgId or t.orgDestinoId = :contextoOrgId)")
    Optional<TrasladoVehiculoJpaEntity> buscar(@Param("id") long id,
                                               @Param("plataforma") boolean plataforma,
                                               @Param("contextoOrgId") long contextoOrgId);

    @Query("select t from TrasladoVehiculoJpaEntity t where t.vehiculoId = :vehiculoId "
            + "and (:plataforma = true or t.orgOrigenId = :contextoOrgId or t.orgDestinoId = :contextoOrgId) "
            + "order by t.fechaEfectiva desc, t.trasladoId desc")
    List<TrasladoVehiculoJpaEntity> listarPorVehiculo(@Param("vehiculoId") long vehiculoId,
                                                      @Param("plataforma") boolean plataforma,
                                                      @Param("contextoOrgId") long contextoOrgId);
}

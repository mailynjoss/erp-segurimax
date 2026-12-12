package com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jpa.repository;

import com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jpa.entity.TipoVehiculoJpaEntity;
import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;

/** Catálogo global: todas las cooperativas lo leen y no hace falta declarar contexto. */
public interface TipoVehiculoJpaRepository extends JpaRepository<TipoVehiculoJpaEntity, Long> {

    boolean existsByCodigo(String codigo);

    List<TipoVehiculoJpaEntity> findAllByOrderByTipoVehiculoIdAsc();
}

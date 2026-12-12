package com.serlogin.api.flota.tipoVehiculo.application.out;

import com.serlogin.api.flota.tipoVehiculo.domain.TipoVehiculo;

import java.util.List;
import java.util.Optional;

public interface TipoVehiculoRepositoryPort {
    TipoVehiculo save(TipoVehiculo tipoVehiculo);

    Optional<TipoVehiculo> findById(Long id);

    List<TipoVehiculo> findAll();

    boolean existsByCodigo(String codigo);
}

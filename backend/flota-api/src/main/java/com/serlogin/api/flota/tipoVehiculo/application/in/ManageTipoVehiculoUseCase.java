package com.serlogin.api.flota.tipoVehiculo.application.in;

import com.serlogin.api.flota.tipoVehiculo.application.in.command.RegisterTipoVehiculoCommand;
import com.serlogin.api.flota.tipoVehiculo.domain.TipoVehiculo;

import java.util.List;

public interface ManageTipoVehiculoUseCase {
    TipoVehiculo register(RegisterTipoVehiculoCommand command);

    TipoVehiculo getById(Long id);

    List<TipoVehiculo> findAll();

    TipoVehiculo activate(Long id);

    TipoVehiculo deactivate(Long id);

}

package com.serlogin.api.flota.vehiculo.application.in;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import com.serlogin.api.flota.vehiculo.application.in.command.RegisterVehiculoCommand;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;

import java.util.List;

public interface ManageVehiculoUseCase {

    Vehiculo register(RegisterVehiculoCommand command);

    Vehiculo getById(Contexto contexto, long vehiculoId);

    /** Sin las bajas por defecto. */
    List<Vehiculo> list(Contexto contexto, boolean incluirBajas);

    Vehiculo updateKm(Contexto contexto, long vehiculoId, int nuevoKm);

    /** Operativo, taller o no operativa. La baja va por darDeBaja. */
    Vehiculo changeEstado(Contexto contexto, long vehiculoId, EstadoVehiculo nuevo);

    Vehiculo darDeBaja(Contexto contexto, long vehiculoId);
}

package com.serlogin.api.flota.trasladoVehiculo.application.in;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.trasladoVehiculo.application.in.command.TrasladarVehiculoCommand;
import com.serlogin.api.flota.trasladoVehiculo.domain.TrasladoVehiculo;

import java.util.List;

public interface ManageTrasladoVehiculoUseCase {

    /** Solo SERLOGIN traslada. Devuelve el traslado que quedó registrado. */
    TrasladoVehiculo trasladar(TrasladarVehiculoCommand command);

    /** Lo ven las dos cooperativas del traslado y SERLOGIN; para cualquier otra es como si no existiera. */
    TrasladoVehiculo getById(Contexto contexto, long trasladoId);

    /** Los traslados de una moto, el más reciente primero, dentro de lo que el contexto puede ver. */
    List<TrasladoVehiculo> listByVehiculo(Contexto contexto, long vehiculoId);
}

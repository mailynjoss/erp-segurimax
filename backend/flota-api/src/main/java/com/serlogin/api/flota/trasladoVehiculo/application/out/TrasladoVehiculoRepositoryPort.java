package com.serlogin.api.flota.trasladoVehiculo.application.out;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.trasladoVehiculo.domain.TrasladoVehiculo;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

public interface TrasladoVehiculoRepositoryPort {

    /**
     * Ejecuta el traslado en la base (flota.trasladar_vehiculo) y devuelve el que quedó registrado.
     * Lanza TrasladoVehiculoInvalidException con el mensaje de la base si la regla lo impide: la moto no existe,
     * está de baja, ya es de esa cooperativa, tiene una orden o un viaje abierto, etc.
     */
    TrasladoVehiculo trasladar(Contexto contexto, long vehiculoId, long orgDestinoId, LocalDate fechaEfectiva,
                               String motivo);

    /** Vacío si no existe o si el contexto no es parte del traslado (no se distingue). */
    Optional<TrasladoVehiculo> findById(Contexto contexto, long trasladoId);

    /** Los traslados de la moto que el contexto puede ver, el más reciente primero. */
    List<TrasladoVehiculo> findByVehiculo(Contexto contexto, long vehiculoId);
}

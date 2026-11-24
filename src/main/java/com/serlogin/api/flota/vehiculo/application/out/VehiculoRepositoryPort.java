package com.serlogin.api.flota.vehiculo.application.out;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;

import java.util.List;
import java.util.Optional;

public interface VehiculoRepositoryPort {

    /**
     * Inserta si el vehículo no tiene id; actualiza si lo tiene. Devuelve el vehículo guardado, con su id.
     * Lanza VehiculoConflictException si la placa ya está en un vehículo activo de CUALQUIER cooperativa:
     * la placa es única en todo el sistema y la autoridad es el índice único de la base (una cooperativa
     * no ve los vehículos de otra, así que no basta con preguntar antes).
     * Lanza VehiculoNotFoundException si se actualiza un vehículo que el contexto no ve.
     */
    Vehiculo save(Contexto contexto, Vehiculo vehiculo);

    /** Vacío si no existe o si es de otra cooperativa (no se distingue). */
    Optional<Vehiculo> findById(Contexto contexto, long vehiculoId);

    /** Los vehículos que el contexto puede ver, por id. Sin las bajas, salvo que se pidan. */
    List<Vehiculo> findAll(Contexto contexto, boolean incluirBajas);
}

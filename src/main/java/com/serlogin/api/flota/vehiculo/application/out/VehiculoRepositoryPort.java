package com.serlogin.api.flota.vehiculo.application.out;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;

import java.util.List;
import java.util.Optional;

public interface VehiculoRepositoryPort {

    /** Inserta si el vehículo no tiene id; actualiza si lo tiene. Devuelve el vehículo guardado, con su id. */
    Vehiculo save(Vehiculo vehiculo);

    /** Vacío si no existe o si es de otra cooperativa (no se distingue). */
    Optional<Vehiculo> findById(Contexto contexto, long vehiculoId);

    /** Los vehículos que el contexto puede ver, por id. Sin las bajas, salvo que se pidan. */
    List<Vehiculo> findAll(Contexto contexto, boolean incluirBajas);

    /**
     * ¿Hay un vehículo activo con esa placa en CUALQUIER cooperativa? La placa es única en todo el
     * sistema. Es una ayuda para dar un mensaje claro; la autoridad es el índice único de la base.
     */
    boolean existsActivoByPlaca(String placa);
}

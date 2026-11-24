package com.serlogin.api.flota.vehiculo.application;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import com.serlogin.api.flota.tipoVehiculo.application.out.TipoVehiculoRepositoryPort;
import com.serlogin.api.flota.tipoVehiculo.domain.TipoVehiculo;
import com.serlogin.api.flota.tipoVehiculo.domain.exceptions.TipoVehiculoNotFoundException;
import com.serlogin.api.flota.vehiculo.application.in.ManageVehiculoUseCase;
import com.serlogin.api.flota.vehiculo.application.in.command.RegisterVehiculoCommand;
import com.serlogin.api.flota.vehiculo.application.out.VehiculoRepositoryPort;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoConflictException;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoInvalidException;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoNotFoundException;

import java.time.Clock;
import java.time.Instant;
import java.util.List;

public class VehiculoService implements ManageVehiculoUseCase {

    private final VehiculoRepositoryPort vehiculos;
    private final TipoVehiculoRepositoryPort tipos;
    private final Clock reloj;

    public VehiculoService(VehiculoRepositoryPort vehiculos, TipoVehiculoRepositoryPort tipos, Clock reloj) {
        this.vehiculos = vehiculos;
        this.tipos = tipos;
        this.reloj = reloj;
    }

    @Override
    public Vehiculo register(RegisterVehiculoCommand c) {
        TipoVehiculo tipo = tipos.findById(c.tipoVehiculoId())
                .orElseThrow(() -> TipoVehiculoNotFoundException.byId(c.tipoVehiculoId()));
        // Decisión D1 de la guía: un tipo inactivo se puede conservar, pero no admite vehículos nuevos.
        if (!tipo.isActive()) {
            throw VehiculoInvalidException.tipoInactivo(tipo.getCodigo());
        }

        Vehiculo nuevo = Vehiculo.registrar(c.contexto().orgId(), c.tipoVehiculoId(), c.placa(),
                new Vehiculo.Ficha(c.numeroUnidad(), c.color(), c.marca(), c.modelo(),
                        c.anio(), c.chasis(), c.motor(), c.cilindraje()));

        // Con la placa ya normalizada que sale de registrar.
        if (vehiculos.existsActivoByPlaca(nuevo.getPlaca())) {
            throw VehiculoConflictException.placaAlreadyRegistered(nuevo.getPlaca());
        }
        return vehiculos.save(nuevo);
    }

    @Override
    public Vehiculo getById(Contexto contexto, long vehiculoId) {
        return vehiculos.findById(contexto, vehiculoId)
                .orElseThrow(() -> VehiculoNotFoundException.byId(vehiculoId));
    }

    @Override
    public List<Vehiculo> list(Contexto contexto, boolean incluirBajas) {
        return vehiculos.findAll(contexto, incluirBajas);
    }

    @Override
    public Vehiculo updateKm(Contexto contexto, long vehiculoId, int nuevoKm) {
        return vehiculos.save(getById(contexto, vehiculoId).actualizarKm(nuevoKm));
    }

    @Override
    public Vehiculo changeEstado(Contexto contexto, long vehiculoId, EstadoVehiculo nuevo) {
        return vehiculos.save(getById(contexto, vehiculoId).cambiarEstado(nuevo));
    }

    @Override
    public Vehiculo darDeBaja(Contexto contexto, long vehiculoId) {
        // Que no tenga asignación ni orden abierta lo exige la base (triggers); el adaptador traduce el rechazo.
        return vehiculos.save(getById(contexto, vehiculoId).darDeBaja(Instant.now(reloj)));
    }
}

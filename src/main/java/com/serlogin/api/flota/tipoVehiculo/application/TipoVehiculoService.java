package com.serlogin.api.flota.tipoVehiculo.application;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.CategoriaVehiculo;
import com.serlogin.api.flota.tipoVehiculo.application.in.ManageTipoVehiculoUseCase;
import com.serlogin.api.flota.tipoVehiculo.application.in.command.RegisterTipoVehiculoCommand;
import com.serlogin.api.flota.tipoVehiculo.application.out.TipoVehiculoRepositoryPort;
import com.serlogin.api.flota.tipoVehiculo.domain.TipoVehiculo;
import com.serlogin.api.flota.tipoVehiculo.domain.exceptions.TipoVehiculoConflictException;
import com.serlogin.api.flota.tipoVehiculo.domain.exceptions.TipoVehiculoNotFoundException;

import java.util.List;

public class TipoVehiculoService implements ManageTipoVehiculoUseCase {

    private final TipoVehiculoRepositoryPort repository;

    public TipoVehiculoService(TipoVehiculoRepositoryPort repository) {
        this.repository = repository;
    }

    @Override
    public TipoVehiculo register(RegisterTipoVehiculoCommand command) {
        CategoriaVehiculo categoria = CategoriaVehiculo.desde(command.categoria());
        TipoVehiculo tipo = TipoVehiculo.create(command.codigo(), command.nombre(), categoria);

        // se comprueba con el código ya normalizado (trim + mayúsculas), el que sale de create
        if (repository.existsByCodigo(tipo.getCodigo())) {
            throw TipoVehiculoConflictException.codigoAlreadyRegistered(tipo.getCodigo());
        }

        return repository.save(tipo);
    }

    @Override
    public TipoVehiculo getById(Long id) {
        return repository.findById(id)
                .orElseThrow(() -> TipoVehiculoNotFoundException.byId(id));
    }

    @Override
    public List<TipoVehiculo> findAll() {
        return repository.findAll();
    }

    @Override
    public TipoVehiculo activate(Long id) {
        TipoVehiculo tipo = getById(id);
        return repository.save(tipo.activate());
    }

    @Override
    public TipoVehiculo deactivate(Long id) {
        TipoVehiculo tipo = getById(id);
        return repository.save(tipo.deactivate());
    }
}

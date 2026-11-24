package com.serlogin.api.flota.tipoVehiculo.infrastructure.memory;

import com.serlogin.api.flota.tipoVehiculo.application.out.TipoVehiculoRepositoryPort;
import com.serlogin.api.flota.tipoVehiculo.domain.TipoVehiculo;

import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.TreeMap;
import java.util.concurrent.atomic.AtomicLong;

/** Repositorio en memoria del catálogo global de tipos (sin organización). El código es único. */
public class InMemoryTipoVehiculoRepository implements TipoVehiculoRepositoryPort {

    private final Map<Long, TipoVehiculo> almacen = new TreeMap<>();
    private final AtomicLong secuencia = new AtomicLong(0);

    @Override
    public synchronized TipoVehiculo save(TipoVehiculo tipo) {
        TipoVehiculo guardado = tipo.getTipoVehiculoId() == null
                ? TipoVehiculo.rehydrate(secuencia.incrementAndGet(), tipo.getCodigo(), tipo.getNombre(),
                        tipo.getCategoria(), tipo.isActive())
                : tipo;
        almacen.put(guardado.getTipoVehiculoId(), guardado);
        return guardado;
    }

    @Override
    public synchronized Optional<TipoVehiculo> findById(Long id) {
        return Optional.ofNullable(almacen.get(id));
    }

    @Override
    public synchronized List<TipoVehiculo> findAll() {
        return List.copyOf(almacen.values());
    }

    @Override
    public synchronized boolean existsByCodigo(String codigo) {
        return almacen.values().stream().anyMatch(t -> t.getCodigo().equals(codigo));
    }
}

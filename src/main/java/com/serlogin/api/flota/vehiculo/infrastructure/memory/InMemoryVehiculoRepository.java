package com.serlogin.api.flota.vehiculo.infrastructure.memory;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.vehiculo.application.out.VehiculoRepositoryPort;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;

import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.TreeMap;
import java.util.concurrent.atomic.AtomicLong;

/**
 * Repositorio en memoria. Imita lo que hace la base: aislamiento por cooperativa (RLS) y placa única
 * entre los vehículos activos de TODAS las cooperativas. Es el que usan las pruebas de los casos de uso;
 * el de Postgres debe cumplir las mismas pruebas.
 */
public class InMemoryVehiculoRepository implements VehiculoRepositoryPort {

    private final Map<Long, Vehiculo> almacen = new TreeMap<>();
    private final AtomicLong secuencia = new AtomicLong(0);

    @Override
    public synchronized Vehiculo save(Vehiculo vehiculo) {
        Vehiculo guardado = vehiculo.getVehiculoId() == null ? vehiculo.conId(secuencia.incrementAndGet()) : vehiculo;
        almacen.put(guardado.getVehiculoId(), guardado);
        return guardado;
    }

    @Override
    public synchronized Optional<Vehiculo> findById(Contexto contexto, long vehiculoId) {
        return Optional.ofNullable(almacen.get(vehiculoId)).filter(v -> contexto.puedeVer(v.getOrgId()));
    }

    @Override
    public synchronized List<Vehiculo> findAll(Contexto contexto, boolean incluirBajas) {
        return almacen.values().stream()
                .filter(v -> contexto.puedeVer(v.getOrgId()))
                .filter(v -> incluirBajas || !v.estaDeBaja())
                .sorted(Comparator.comparing(Vehiculo::getVehiculoId))
                .toList();
    }

    @Override
    public synchronized boolean existsActivoByPlaca(String placa) {
        return almacen.values().stream().anyMatch(v -> !v.estaDeBaja() && v.getPlaca().equals(placa));
    }
}

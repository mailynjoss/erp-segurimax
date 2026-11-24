package com.serlogin.api.flota.vehiculo.infrastructure.memory;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.vehiculo.application.out.VehiculoRepositoryPort;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoConflictException;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoNotFoundException;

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
    public synchronized Vehiculo save(Contexto contexto, Vehiculo vehiculo) {
        if (vehiculo.getVehiculoId() == null) {
            boolean placaEnUso = almacen.values().stream()
                    .anyMatch(v -> !v.estaDeBaja() && v.getPlaca().equals(vehiculo.getPlaca()));
            if (placaEnUso) {
                throw VehiculoConflictException.placaAlreadyRegistered(vehiculo.getPlaca());
            }
            Vehiculo nuevo = vehiculo.conId(secuencia.incrementAndGet());
            almacen.put(nuevo.getVehiculoId(), nuevo);
            return nuevo;
        }
        Vehiculo existente = almacen.get(vehiculo.getVehiculoId());
        if (existente == null || !contexto.puedeVer(existente.getOrgId())) {
            throw VehiculoNotFoundException.byId(vehiculo.getVehiculoId());
        }
        almacen.put(vehiculo.getVehiculoId(), vehiculo);
        return vehiculo;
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
}

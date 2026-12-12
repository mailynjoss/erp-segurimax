package com.serlogin.api.flota.trasladoVehiculo.infrastructure.memory;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.trasladoVehiculo.EstadoTraslado;
import com.serlogin.api.flota.trasladoVehiculo.application.out.TrasladoVehiculoRepositoryPort;
import com.serlogin.api.flota.trasladoVehiculo.domain.TrasladoVehiculo;
import com.serlogin.api.flota.trasladoVehiculo.domain.exceptions.TrasladoVehiculoInvalidException;

import java.time.LocalDate;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.TreeMap;
import java.util.concurrent.atomic.AtomicLong;

/**
 * Repositorio en memoria. Imita lo esencial de flota.trasladar_vehiculo(): la moto tiene que existir y no puede
 * pasar a la cooperativa que ya la tiene; el traslado queda con el origen y el km de la moto, y el traslado lo ven
 * sus dos partes y SERLOGIN (RLS). Las motos de prueba se dan de alta con registrarVehiculo. Es el que usan las
 * pruebas de los casos de uso; el de Postgres debe cumplir las mismas pruebas.
 */
public class InMemoryTrasladoVehiculoRepository implements TrasladoVehiculoRepositoryPort {

    private record Moto(long orgId, int km) {
    }

    private final Map<Long, Moto> motos = new HashMap<>();
    private final Map<Long, TrasladoVehiculo> almacen = new TreeMap<>();
    private final AtomicLong secuencia = new AtomicLong(0);

    /** Da de alta una moto de prueba: de qué cooperativa es y con cuántos km. */
    public synchronized void registrarVehiculo(long vehiculoId, long orgId, int km) {
        motos.put(vehiculoId, new Moto(orgId, km));
    }

    @Override
    public synchronized TrasladoVehiculo trasladar(Contexto contexto, long vehiculoId, long orgDestinoId,
                                                   LocalDate fechaEfectiva, String motivo) {
        Moto moto = motos.get(vehiculoId);
        if (moto == null) {
            throw TrasladoVehiculoInvalidException.reglaDeLaBase("El vehículo " + vehiculoId + " no existe");
        }
        if (moto.orgId() == orgDestinoId) {
            throw TrasladoVehiculoInvalidException.reglaDeLaBase(
                    "El vehículo " + vehiculoId + " ya pertenece a esa organización");
        }
        TrasladoVehiculo traslado = TrasladoVehiculo.rehydrate(secuencia.incrementAndGet(), vehiculoId, moto.orgId(),
                orgDestinoId, fechaEfectiva, moto.km(), motivo, EstadoTraslado.EJECUTADO, contexto.usuarioId());
        almacen.put(traslado.getTrasladoId(), traslado);
        motos.put(vehiculoId, new Moto(orgDestinoId, moto.km()));
        return traslado;
    }

    @Override
    public synchronized Optional<TrasladoVehiculo> findById(Contexto contexto, long trasladoId) {
        return Optional.ofNullable(almacen.get(trasladoId)).filter(t -> esParte(contexto, t));
    }

    @Override
    public synchronized List<TrasladoVehiculo> findByVehiculo(Contexto contexto, long vehiculoId) {
        return almacen.values().stream()
                .filter(t -> t.getVehiculoId() == vehiculoId)
                .filter(t -> esParte(contexto, t))
                .sorted(Comparator.comparing(TrasladoVehiculo::getFechaEfectiva)
                        .thenComparing(TrasladoVehiculo::getTrasladoId).reversed())
                .toList();
    }

    private static boolean esParte(Contexto contexto, TrasladoVehiculo t) {
        return contexto.puedeVer(t.getOrgOrigenId()) || contexto.puedeVer(t.getOrgDestinoId());
    }
}

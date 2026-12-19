package com.serlogin.api.flota.trasladoVehiculo.infrastructure.persistence.jpa;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.trasladoVehiculo.EstadoTraslado;
import com.serlogin.api.flota.shared.infrastructure.jpa.ContextoJpa;
import com.serlogin.api.flota.trasladoVehiculo.application.out.TrasladoVehiculoRepositoryPort;
import com.serlogin.api.flota.trasladoVehiculo.domain.TrasladoVehiculo;
import com.serlogin.api.flota.trasladoVehiculo.domain.exceptions.TrasladoNotFoundException;
import com.serlogin.api.flota.trasladoVehiculo.domain.exceptions.TrasladoVehiculoInvalidException;
import com.serlogin.api.flota.trasladoVehiculo.infrastructure.persistence.jpa.entity.TrasladoVehiculoJpaEntity;
import com.serlogin.api.flota.trasladoVehiculo.infrastructure.persistence.jpa.repository.TrasladoVehiculoJpaRepository;
import jakarta.persistence.EntityManager;
import jakarta.persistence.PersistenceException;
import org.springframework.dao.DataAccessException;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.sql.SQLException;
import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

/**
 * Implementa el puerto de traslado con JPA. Para trasladar llama a la función flota.trasladar_vehiculo() de la base
 * (la única que escribe el traslado) y luego lee el registro. Cada operación es una transacción que declara primero la
 * cooperativa (app.org_id) para que la seguridad por fila filtre.
 */
@Component
public class TrasladoVehiculoJpaAdapter implements TrasladoVehiculoRepositoryPort {

    private final TrasladoVehiculoJpaRepository repository;
    private final EntityManager entityManager;

    public TrasladoVehiculoJpaAdapter(TrasladoVehiculoJpaRepository repository, EntityManager entityManager) {
        this.repository = repository;
        this.entityManager = entityManager;
    }

    // Llama a la función de la base y devuelve el traslado que dejó registrado.
    @Override
    @Transactional
    public TrasladoVehiculo trasladar(Contexto contexto, long vehiculoId, long orgDestinoId, LocalDate fechaEfectiva,
                                      String motivo) {
        ContextoJpa.declarar(entityManager, contexto);
        long trasladoId;
        try {
            Object resultado = entityManager.createNativeQuery(
                            "SELECT flota.trasladar_vehiculo(CAST(?1 AS bigint), CAST(?2 AS bigint), "
                                    + "CAST(?3 AS date), CAST(?4 AS text))")
                    .setParameter(1, vehiculoId)
                    .setParameter(2, orgDestinoId)
                    .setParameter(3, fechaEfectiva)
                    .setParameter(4, motivo)
                    .getSingleResult();
            trasladoId = ((Number) resultado).longValue();
        } catch (PersistenceException | DataAccessException e) {
            throw traducir(e);
        }
        return repository.buscar(trasladoId, contexto.plataforma(), contexto.orgId())
                .map(this::toDomain)
                .orElseThrow(() -> TrasladoNotFoundException.byId(trasladoId));
    }

    // Busca por id dentro de lo que el contexto puede ver.
    @Override
    @Transactional(readOnly = true)
    public Optional<TrasladoVehiculo> findById(Contexto contexto, long trasladoId) {
        ContextoJpa.declarar(entityManager, contexto);
        return repository.buscar(trasladoId, contexto.plataforma(), contexto.orgId()).map(this::toDomain);
    }

    // Los traslados de la moto que el contexto puede ver, el más reciente primero.
    @Override
    @Transactional(readOnly = true)
    public List<TrasladoVehiculo> findByVehiculo(Contexto contexto, long vehiculoId) {
        ContextoJpa.declarar(entityManager, contexto);
        return repository.listarPorVehiculo(vehiculoId, contexto.plataforma(), contexto.orgId())
                .stream().map(this::toDomain).toList();
    }

    private TrasladoVehiculo toDomain(TrasladoVehiculoJpaEntity e) {
        return TrasladoVehiculo.rehydrate(e.getTrasladoId(), e.getVehiculoId(), e.getOrgOrigenId(),
                e.getOrgDestinoId(), e.getFechaEfectiva(), e.getKmAlTraslado(), e.getMotivo(),
                EstadoTraslado.desde(e.getEstado()), e.getSolicitadoPor());
    }

    /**
     * La función de la base rechaza con "raise exception" (SQLState P0001) cuando una regla lo impide: la moto no
     * existe o está de baja, ya es de esa cooperativa, tiene una orden o un viaje abierto, etc. Se devuelve el mensaje
     * de la base, que ya está redactado para el usuario. Cualquier otro error se deja pasar tal cual.
     */
    private static RuntimeException traducir(RuntimeException e) {
        for (Throwable causa = e; causa != null; causa = causa.getCause()) {
            if (causa instanceof SQLException sql && "P0001".equals(sql.getSQLState())) {
                String mensaje = sql.getMessage();
                mensaje = mensaje.startsWith("ERROR: ") ? mensaje.substring(7) : mensaje;
                int salto = mensaje.indexOf('\n');
                return TrasladoVehiculoInvalidException.reglaDeLaBase(salto < 0 ? mensaje : mensaje.substring(0, salto));
            }
            if (causa.getCause() == causa) {
                break;
            }
        }
        return e;
    }
}

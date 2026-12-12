package com.serlogin.api.flota.vehiculo.infrastructure.persistence.jpa;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import com.serlogin.api.flota.shared.infrastructure.jpa.ContextoJpa;
import com.serlogin.api.flota.vehiculo.application.out.VehiculoRepositoryPort;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoConflictException;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoNotFoundException;
import com.serlogin.api.flota.vehiculo.infrastructure.persistence.jpa.entity.VehiculoJpaEntity;
import com.serlogin.api.flota.vehiculo.infrastructure.persistence.jpa.repository.VehiculoJpaRepository;
import jakarta.persistence.EntityManager;
import org.springframework.dao.DataAccessException;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.sql.SQLException;
import java.util.List;
import java.util.Optional;

/**
 * Implementa el puerto de vehículo con JPA (igual que los JpaAdapter de Kumbria): convierte entre el dominio y
 * la entidad, delega en el repositorio y traduce los errores de la base a errores de dominio. Cada operación
 * es una transacción que declara primero la cooperativa (app.org_id) para que la seguridad por fila filtre.
 */
@Component
public class VehiculoJpaAdapter implements VehiculoRepositoryPort {

    private final VehiculoJpaRepository repository;
    private final EntityManager entityManager;

    public VehiculoJpaAdapter(VehiculoJpaRepository repository, EntityManager entityManager) {
        this.repository = repository;
        this.entityManager = entityManager;
    }

    // Guarda el vehículo: inserta si es nuevo y actualiza si ya tiene id.
    @Override
    @Transactional
    public Vehiculo save(Contexto contexto, Vehiculo vehiculo) {
        ContextoJpa.declarar(entityManager, contexto);
        try {
            VehiculoJpaEntity nueva = toEntity(vehiculo);
            if (vehiculo.getVehiculoId() == null) {
                return toDomain(repository.saveAndFlush(nueva));
            }
            // Vacío: no existe o es de otra cooperativa (la base no deja verla). Se responde igual.
            VehiculoJpaEntity existente = repository
                    .buscar(vehiculo.getVehiculoId(), contexto.plataforma(), contexto.orgId())
                    .orElseThrow(() -> VehiculoNotFoundException.byId(vehiculo.getVehiculoId()));
            existente.actualizarDesde(nueva);
            return toDomain(repository.saveAndFlush(existente));
        } catch (DataAccessException e) {
            throw traducir(e, vehiculo);
        }
    }

    // Busca por id dentro de lo que el contexto puede ver.
    @Override
    @Transactional(readOnly = true)
    public Optional<Vehiculo> findById(Contexto contexto, long vehiculoId) {
        ContextoJpa.declarar(entityManager, contexto);
        return repository.buscar(vehiculoId, contexto.plataforma(), contexto.orgId()).map(this::toDomain);
    }

    // Lista lo que el contexto puede ver, con o sin las bajas.
    @Override
    @Transactional(readOnly = true)
    public List<Vehiculo> findAll(Contexto contexto, boolean incluirBajas) {
        ContextoJpa.declarar(entityManager, contexto);
        return repository.listar(contexto.plataforma(), contexto.orgId(), incluirBajas)
                .stream().map(this::toDomain).toList();
    }

    private VehiculoJpaEntity toEntity(Vehiculo v) {
        Vehiculo.Ficha f = v.getFicha();
        return new VehiculoJpaEntity(
                v.getVehiculoId(), v.getOrgId(), v.getTipoVehiculoId(), v.getPlaca(),
                f.numeroUnidad(), f.color(), f.marca(), f.modelo(), f.anio(), f.chasis(), f.motor(), f.cilindraje(),
                v.getKmActuales(), v.getEstado().valorDdl(), v.getDeletedAt());
    }

    private Vehiculo toDomain(VehiculoJpaEntity e) {
        return Vehiculo.rehydrate(
                e.getVehiculoId(), e.getOrgId(), e.getTipoVehiculoId(), e.getPlaca(),
                new Vehiculo.Ficha(e.getNumeroUnidad(), e.getColor(), e.getMarca(), e.getModelo(), e.getAnio(),
                        e.getChasis(), e.getMotor(), e.getCilindraje()),
                e.getKmActuales(), EstadoVehiculo.desde(e.getEstado()), e.getDeletedAt());
    }

    /**
     * Traduce lo que rechaza la base por su SQLState: 23505 es la placa repetida (uq_vehiculo_placa; la única
     * unicidad que este adaptador puede violar) y P0001 es una regla de los triggers ("raise exception"),
     * p. ej. dar de baja con una asignación vigente. Una regla que rechaza el cambio es un conflicto, no un 500.
     */
    private static RuntimeException traducir(DataAccessException e, Vehiculo vehiculo) {
        if (e.getMostSpecificCause() instanceof SQLException sql) {
            if ("23505".equals(sql.getSQLState())) {
                return VehiculoConflictException.placaAlreadyRegistered(vehiculo.getPlaca());
            }
            if ("P0001".equals(sql.getSQLState())) {
                String mensaje = sql.getMessage();
                mensaje = mensaje.startsWith("ERROR: ") ? mensaje.substring(7) : mensaje;
                int salto = mensaje.indexOf('\n');
                return VehiculoConflictException.reglaDeLaBase(salto < 0 ? mensaje : mensaje.substring(0, salto));
            }
        }
        return e;
    }
}

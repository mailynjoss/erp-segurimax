package com.serlogin.api.flota.vehiculo.infrastructure.persistence.jdbc;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import com.serlogin.api.flota.vehiculo.application.out.VehiculoRepositoryPort;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoConflictException;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoNotFoundException;
import com.serlogin.api.flota.vehiculo.infrastructure.persistence.jdbc.entity.VehiculoJdbcEntity;
import com.serlogin.api.flota.vehiculo.infrastructure.persistence.jdbc.repository.VehiculoJdbcRepository;
import org.springframework.dao.DataAccessException;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.jdbc.UncategorizedSQLException;
import org.springframework.stereotype.Component;

import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;

/**
 * Implementa el puerto de vehículo con JDBC (equivale al JpaAdapter de Kumbria): convierte entre el dominio y
 * la fila (entity), delega el SQL en el repositorio y traduce los errores de la base a errores de dominio.
 */
@Component
public class VehiculoJdbcAdapter implements VehiculoRepositoryPort {

    private final VehiculoJdbcRepository repository;

    public VehiculoJdbcAdapter(VehiculoJdbcRepository repository) {
        this.repository = repository;
    }

    // Guarda el vehículo: inserta si es nuevo y actualiza si ya tiene id.
    @Override
    public Vehiculo save(Contexto contexto, Vehiculo vehiculo) {
        VehiculoJdbcEntity entity = toEntity(vehiculo);
        try {
            if (vehiculo.getVehiculoId() == null) {
                return toDomain(repository.insert(contexto, entity));
            }
            // 0 filas: no existe o es de otra cooperativa (la base no deja verla). Se responde igual.
            if (repository.update(contexto, entity) == 0) {
                throw VehiculoNotFoundException.byId(vehiculo.getVehiculoId());
            }
            return vehiculo;
        } catch (DuplicateKeyException e) {
            // La única restricción de unicidad que este adaptador puede violar es la de la placa (uq_vehiculo_placa).
            throw VehiculoConflictException.placaAlreadyRegistered(vehiculo.getPlaca());
        } catch (DataAccessException e) {
            throw traducirRegla(e);
        }
    }

    // Busca por id dentro de lo que el contexto puede ver.
    @Override
    public Optional<Vehiculo> findById(Contexto contexto, long vehiculoId) {
        return repository.findById(contexto, vehiculoId).map(this::toDomain);
    }

    // Lista lo que el contexto puede ver, con o sin las bajas.
    @Override
    public List<Vehiculo> findAll(Contexto contexto, boolean incluirBajas) {
        return repository.findAll(contexto, incluirBajas).stream().map(this::toDomain).toList();
    }

    private VehiculoJdbcEntity toEntity(Vehiculo v) {
        Vehiculo.Ficha f = v.getFicha();
        return new VehiculoJdbcEntity(
                v.getVehiculoId(), v.getOrgId(), v.getTipoVehiculoId(), v.getPlaca(),
                f.numeroUnidad(), f.color(), f.marca(), f.modelo(), f.anio(), f.chasis(), f.motor(), f.cilindraje(),
                v.getKmActuales(), v.getEstado().valorDdl(),
                v.getDeletedAt() == null ? null : OffsetDateTime.ofInstant(v.getDeletedAt(), ZoneOffset.UTC));
    }

    private Vehiculo toDomain(VehiculoJdbcEntity e) {
        return Vehiculo.rehydrate(
                e.vehiculoId(), e.orgId(), e.tipoVehiculoId(), e.placa(),
                new Vehiculo.Ficha(e.numeroUnidad(), e.color(), e.marca(), e.modelo(), e.anio(), e.chasis(),
                        e.motor(), e.cilindraje()),
                e.kmActuales(), EstadoVehiculo.desde(e.estado()),
                e.deletedAt() == null ? null : e.deletedAt().toInstant());
    }

    /**
     * Las reglas de los triggers de la base (SQLState P0001, "raise exception") llegan como un error de
     * SQL sin categoría. Una regla que rechaza el cambio es un conflicto, no un error del servidor.
     */
    private static RuntimeException traducirRegla(DataAccessException e) {
        if (e instanceof UncategorizedSQLException u && "P0001".equals(u.getSQLException().getSQLState())) {
            String mensaje = u.getSQLException().getMessage();
            mensaje = mensaje.startsWith("ERROR: ") ? mensaje.substring(7) : mensaje;
            int salto = mensaje.indexOf('\n');
            return VehiculoConflictException.reglaDeLaBase(salto < 0 ? mensaje : mensaje.substring(0, salto));
        }
        return e;
    }
}

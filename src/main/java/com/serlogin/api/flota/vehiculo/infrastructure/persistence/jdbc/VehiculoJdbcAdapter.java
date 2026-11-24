package com.serlogin.api.flota.vehiculo.infrastructure.persistence.jdbc;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import com.serlogin.api.flota.shared.infrastructure.jdbc.ContextoJdbc;
import com.serlogin.api.flota.vehiculo.application.out.VehiculoRepositoryPort;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoConflictException;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoNotFoundException;
import org.springframework.dao.DataAccessException;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.jdbc.UncategorizedSQLException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;

/**
 * Persistencia de flota.vehiculo con JDBC. Cada operación corre en una transacción que declara primero
 * la cooperativa (app.org_id): la seguridad por fila de la base filtra, y además cada consulta filtra
 * por org_id (salvo SERLOGIN) como segunda barrera. Nunca escribe org_id ni placa en un UPDATE: la
 * cooperativa solo cambia con flota.trasladar_vehiculo().
 */
@Component
public class VehiculoJdbcAdapter implements VehiculoRepositoryPort {

    private static final String COLUMNAS = "vehiculo_id, org_id, tipo_vehiculo_id, placa, numero_unidad, color, "
            + "marca, modelo, anio, chasis, motor, cilindraje, km_actuales, estado, deleted_at";

    private final JdbcTemplate jdbc;
    private final TransactionTemplate transaccion;

    public VehiculoJdbcAdapter(JdbcTemplate jdbc, TransactionTemplate transaccion) {
        this.jdbc = jdbc;
        this.transaccion = transaccion;
    }

    @Override
    public Vehiculo save(Contexto contexto, Vehiculo vehiculo) {
        try {
            return transaccion.execute(estado -> {
                ContextoJdbc.declarar(jdbc, contexto);
                return vehiculo.getVehiculoId() == null ? insertar(contexto, vehiculo) : actualizar(contexto, vehiculo);
            });
        } catch (DuplicateKeyException e) {
            // La única restricción de unicidad que este adaptador puede violar es la de la placa (uq_vehiculo_placa).
            throw VehiculoConflictException.placaAlreadyRegistered(vehiculo.getPlaca());
        } catch (DataAccessException e) {
            throw traducirRegla(e);
        }
    }

    @Override
    public Optional<Vehiculo> findById(Contexto contexto, long vehiculoId) {
        return transaccion.execute(estado -> {
            ContextoJdbc.declarar(jdbc, contexto);
            List<Vehiculo> filas = jdbc.query(
                    "SELECT " + COLUMNAS + " FROM flota.vehiculo WHERE vehiculo_id = ? AND (? OR org_id = ?)",
                    this::mapear, vehiculoId, contexto.plataforma(), contexto.orgId());
            return filas.stream().findFirst();
        });
    }

    @Override
    public List<Vehiculo> findAll(Contexto contexto, boolean incluirBajas) {
        return transaccion.execute(estado -> {
            ContextoJdbc.declarar(jdbc, contexto);
            return jdbc.query(
                    "SELECT " + COLUMNAS + " FROM flota.vehiculo WHERE (? OR org_id = ?) AND (? OR deleted_at IS NULL) "
                            + "ORDER BY vehiculo_id",
                    this::mapear, contexto.plataforma(), contexto.orgId(), incluirBajas);
        });
    }

    private Vehiculo insertar(Contexto contexto, Vehiculo v) {
        Vehiculo.Ficha f = v.getFicha();
        // La cooperativa del vehículo nuevo es la del contexto; la base lo exige con su política de escritura.
        Long id = jdbc.queryForObject(
                "INSERT INTO flota.vehiculo (org_id, tipo_vehiculo_id, placa, numero_unidad, color, marca, modelo, anio, "
                        + "chasis, motor, cilindraje, km_actuales, estado, deleted_at) "
                        + "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING vehiculo_id",
                Long.class,
                v.getOrgId(), v.getTipoVehiculoId(), v.getPlaca(), f.numeroUnidad(), f.color(), f.marca(), f.modelo(),
                f.anio(), f.chasis(), f.motor(), f.cilindraje(), v.getKmActuales(), v.getEstado().valorDdl(),
                fechaBaja(v));
        return v.conId(id);
    }

    private Vehiculo actualizar(Contexto contexto, Vehiculo v) {
        Vehiculo.Ficha f = v.getFicha();
        int filas = jdbc.update(
                "UPDATE flota.vehiculo SET tipo_vehiculo_id = ?, numero_unidad = ?, color = ?, marca = ?, modelo = ?, "
                        + "anio = ?, chasis = ?, motor = ?, cilindraje = ?, km_actuales = ?, estado = ?, deleted_at = ? "
                        + "WHERE vehiculo_id = ? AND (? OR org_id = ?)",
                v.getTipoVehiculoId(), f.numeroUnidad(), f.color(), f.marca(), f.modelo(), f.anio(), f.chasis(),
                f.motor(), f.cilindraje(), v.getKmActuales(), v.getEstado().valorDdl(), fechaBaja(v),
                v.getVehiculoId(), contexto.plataforma(), contexto.orgId());
        // 0 filas: no existe o es de otra cooperativa (la base no deja verla). Se responde igual.
        if (filas == 0) {
            throw VehiculoNotFoundException.byId(v.getVehiculoId());
        }
        return v;
    }

    private static OffsetDateTime fechaBaja(Vehiculo v) {
        return v.getDeletedAt() == null ? null : OffsetDateTime.ofInstant(v.getDeletedAt(), ZoneOffset.UTC);
    }

    private Vehiculo mapear(ResultSet rs, int fila) throws SQLException {
        OffsetDateTime baja = rs.getObject("deleted_at", OffsetDateTime.class);
        return Vehiculo.rehydrate(
                rs.getLong("vehiculo_id"),
                rs.getLong("org_id"),
                rs.getLong("tipo_vehiculo_id"),
                rs.getString("placa"),
                new Vehiculo.Ficha(entero(rs, "numero_unidad"), rs.getString("color"), rs.getString("marca"),
                        rs.getString("modelo"), entero(rs, "anio"), rs.getString("chasis"), rs.getString("motor"),
                        entero(rs, "cilindraje")),
                rs.getInt("km_actuales"),
                EstadoVehiculo.desde(rs.getString("estado")),
                baja == null ? null : baja.toInstant());
    }

    private static Integer entero(ResultSet rs, String columna) throws SQLException {
        int valor = rs.getInt(columna);
        return rs.wasNull() ? null : valor;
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

package com.serlogin.api.flota.vehiculo.infrastructure.persistence.jdbc.repository;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.infrastructure.jdbc.ContextoJdbc;
import com.serlogin.api.flota.vehiculo.infrastructure.persistence.jdbc.entity.VehiculoJdbcEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.support.TransactionTemplate;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;

/**
 * El SQL de flota.vehiculo (equivale al JpaRepository de Kumbria). Cada operación corre en una transacción
 * que declara primero la cooperativa (app.org_id): la seguridad por fila de la base filtra, y además cada
 * consulta filtra por org_id (salvo SERLOGIN) como segunda barrera. El UPDATE nunca toca org_id ni placa:
 * la cooperativa solo cambia con flota.trasladar_vehiculo().
 */
@Repository
public class VehiculoJdbcRepository {

    private static final String COLUMNAS = "vehiculo_id, org_id, tipo_vehiculo_id, placa, numero_unidad, color, "
            + "marca, modelo, anio, chasis, motor, cilindraje, km_actuales, estado, deleted_at";

    private final JdbcTemplate jdbc;
    private final TransactionTemplate transaccion;

    public VehiculoJdbcRepository(JdbcTemplate jdbc, TransactionTemplate transaccion) {
        this.jdbc = jdbc;
        this.transaccion = transaccion;
    }

    /** Inserta y devuelve la fila con el id que generó la base. */
    public VehiculoJdbcEntity insert(Contexto contexto, VehiculoJdbcEntity e) {
        return transaccion.execute(estado -> {
            ContextoJdbc.declarar(jdbc, contexto);
            Long id = jdbc.queryForObject(
                    "INSERT INTO flota.vehiculo (org_id, tipo_vehiculo_id, placa, numero_unidad, color, marca, modelo, "
                            + "anio, chasis, motor, cilindraje, km_actuales, estado, deleted_at) "
                            + "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING vehiculo_id",
                    Long.class,
                    e.orgId(), e.tipoVehiculoId(), e.placa(), e.numeroUnidad(), e.color(), e.marca(), e.modelo(),
                    e.anio(), e.chasis(), e.motor(), e.cilindraje(), e.kmActuales(), e.estado(), e.deletedAt());
            return e.conId(id);
        });
    }

    /** Devuelve las filas afectadas: 0 si no existe o es de otra cooperativa (la base no deja verla). */
    public int update(Contexto contexto, VehiculoJdbcEntity e) {
        return transaccion.execute(estado -> {
            ContextoJdbc.declarar(jdbc, contexto);
            return jdbc.update(
                    "UPDATE flota.vehiculo SET tipo_vehiculo_id = ?, numero_unidad = ?, color = ?, marca = ?, "
                            + "modelo = ?, anio = ?, chasis = ?, motor = ?, cilindraje = ?, km_actuales = ?, "
                            + "estado = ?, deleted_at = ? WHERE vehiculo_id = ? AND (? OR org_id = ?)",
                    e.tipoVehiculoId(), e.numeroUnidad(), e.color(), e.marca(), e.modelo(), e.anio(), e.chasis(),
                    e.motor(), e.cilindraje(), e.kmActuales(), e.estado(), e.deletedAt(),
                    e.vehiculoId(), contexto.plataforma(), contexto.orgId());
        });
    }

    public Optional<VehiculoJdbcEntity> findById(Contexto contexto, long vehiculoId) {
        return transaccion.execute(estado -> {
            ContextoJdbc.declarar(jdbc, contexto);
            return jdbc.query(
                    "SELECT " + COLUMNAS + " FROM flota.vehiculo WHERE vehiculo_id = ? AND (? OR org_id = ?)",
                    this::mapear, vehiculoId, contexto.plataforma(), contexto.orgId()).stream().findFirst();
        });
    }

    public List<VehiculoJdbcEntity> findAll(Contexto contexto, boolean incluirBajas) {
        return transaccion.execute(estado -> {
            ContextoJdbc.declarar(jdbc, contexto);
            return jdbc.query(
                    "SELECT " + COLUMNAS + " FROM flota.vehiculo WHERE (? OR org_id = ?) AND (? OR deleted_at IS NULL) "
                            + "ORDER BY vehiculo_id",
                    this::mapear, contexto.plataforma(), contexto.orgId(), incluirBajas);
        });
    }

    private VehiculoJdbcEntity mapear(ResultSet rs, int fila) throws SQLException {
        return new VehiculoJdbcEntity(
                rs.getLong("vehiculo_id"),
                rs.getLong("org_id"),
                rs.getLong("tipo_vehiculo_id"),
                rs.getString("placa"),
                entero(rs, "numero_unidad"),
                rs.getString("color"),
                rs.getString("marca"),
                rs.getString("modelo"),
                entero(rs, "anio"),
                rs.getString("chasis"),
                rs.getString("motor"),
                entero(rs, "cilindraje"),
                rs.getInt("km_actuales"),
                rs.getString("estado"),
                rs.getObject("deleted_at", OffsetDateTime.class));
    }

    private static Integer entero(ResultSet rs, String columna) throws SQLException {
        int valor = rs.getInt(columna);
        return rs.wasNull() ? null : valor;
    }
}

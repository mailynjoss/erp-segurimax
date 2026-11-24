package com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jdbc.repository;

import com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jdbc.entity.TipoVehiculoJdbcEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.List;
import java.util.Optional;

/**
 * El SQL del catálogo global flota.tipo_vehiculo: sin organización, todas las cooperativas lo leen y no
 * necesita declarar contexto. Escribirlo es de SERLOGIN (política de la base); por ahora lo siembra el DDL.
 */
@Repository
public class TipoVehiculoJdbcRepository {

    private static final String COLUMNAS = "tipo_vehiculo_id, codigo, nombre, categoria, activo";

    private final JdbcTemplate jdbc;

    public TipoVehiculoJdbcRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public Optional<TipoVehiculoJdbcEntity> findById(Long id) {
        return jdbc.query("SELECT " + COLUMNAS + " FROM flota.tipo_vehiculo WHERE tipo_vehiculo_id = ?",
                this::mapear, id).stream().findFirst();
    }

    public List<TipoVehiculoJdbcEntity> findAll() {
        return jdbc.query("SELECT " + COLUMNAS + " FROM flota.tipo_vehiculo ORDER BY tipo_vehiculo_id", this::mapear);
    }

    public boolean existsByCodigo(String codigo) {
        return Boolean.TRUE.equals(jdbc.queryForObject(
                "SELECT EXISTS (SELECT 1 FROM flota.tipo_vehiculo WHERE codigo = ?)", Boolean.class, codigo));
    }

    private TipoVehiculoJdbcEntity mapear(ResultSet rs, int fila) throws SQLException {
        return new TipoVehiculoJdbcEntity(rs.getLong("tipo_vehiculo_id"), rs.getString("codigo"),
                rs.getString("nombre"), rs.getString("categoria"), rs.getBoolean("activo"));
    }
}

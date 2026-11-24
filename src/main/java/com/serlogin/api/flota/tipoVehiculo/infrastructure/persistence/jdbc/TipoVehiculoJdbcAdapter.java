package com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jdbc;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.CategoriaVehiculo;
import com.serlogin.api.flota.tipoVehiculo.application.out.TipoVehiculoRepositoryPort;
import com.serlogin.api.flota.tipoVehiculo.domain.TipoVehiculo;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Component;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.List;
import java.util.Optional;

/**
 * Lectura del catálogo global flota.tipo_vehiculo (sin organización; todas las cooperativas lo leen).
 * Escribirlo es de SERLOGIN (política de la base) y el puerto aún no recibe el contexto de plataforma:
 * por ahora el catálogo lo siembra el DDL.
 */
@Component
public class TipoVehiculoJdbcAdapter implements TipoVehiculoRepositoryPort {

    private static final String COLUMNAS = "tipo_vehiculo_id, codigo, nombre, categoria, activo";

    private final JdbcTemplate jdbc;

    public TipoVehiculoJdbcAdapter(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @Override
    public TipoVehiculo save(TipoVehiculo tipoVehiculo) {
        throw new UnsupportedOperationException(
                "El catálogo de tipos de vehículo lo administra SERLOGIN; falta el contexto de plataforma en el puerto");
    }

    @Override
    public Optional<TipoVehiculo> findById(Long id) {
        return jdbc.query("SELECT " + COLUMNAS + " FROM flota.tipo_vehiculo WHERE tipo_vehiculo_id = ?",
                this::mapear, id).stream().findFirst();
    }

    @Override
    public List<TipoVehiculo> findAll() {
        return jdbc.query("SELECT " + COLUMNAS + " FROM flota.tipo_vehiculo ORDER BY tipo_vehiculo_id", this::mapear);
    }

    @Override
    public boolean existsByCodigo(String codigo) {
        Boolean existe = jdbc.queryForObject(
                "SELECT EXISTS (SELECT 1 FROM flota.tipo_vehiculo WHERE codigo = ?)", Boolean.class, codigo);
        return Boolean.TRUE.equals(existe);
    }

    private TipoVehiculo mapear(ResultSet rs, int fila) throws SQLException {
        return TipoVehiculo.rehydrate(
                rs.getLong("tipo_vehiculo_id"),
                rs.getString("codigo"),
                rs.getString("nombre"),
                CategoriaVehiculo.desde(rs.getString("categoria")),
                rs.getBoolean("activo"));
    }
}

package com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jdbc;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.CategoriaVehiculo;
import com.serlogin.api.flota.tipoVehiculo.application.out.TipoVehiculoRepositoryPort;
import com.serlogin.api.flota.tipoVehiculo.domain.TipoVehiculo;
import com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jdbc.entity.TipoVehiculoJdbcEntity;
import com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jdbc.repository.TipoVehiculoJdbcRepository;
import org.springframework.stereotype.Component;

import java.util.List;
import java.util.Optional;

/**
 * Implementa el puerto del catálogo de tipos con JDBC (equivale al JpaAdapter de Kumbria). Por ahora solo
 * lee: escribir el catálogo es de SERLOGIN y el puerto aún no recibe el contexto de plataforma.
 */
@Component
public class TipoVehiculoJdbcAdapter implements TipoVehiculoRepositoryPort {

    private final TipoVehiculoJdbcRepository repository;

    public TipoVehiculoJdbcAdapter(TipoVehiculoJdbcRepository repository) {
        this.repository = repository;
    }

    @Override
    public TipoVehiculo save(TipoVehiculo tipoVehiculo) {
        throw new UnsupportedOperationException(
                "El catálogo de tipos de vehículo lo administra SERLOGIN; falta el contexto de plataforma en el puerto");
    }

    // Busca el tipo por id y lo convierte a dominio.
    @Override
    public Optional<TipoVehiculo> findById(Long id) {
        return repository.findById(id).map(this::toDomain);
    }

    // Lista todos los tipos y los convierte a dominio.
    @Override
    public List<TipoVehiculo> findAll() {
        return repository.findAll().stream().map(this::toDomain).toList();
    }

    // Verifica si ya existe un tipo con ese código.
    @Override
    public boolean existsByCodigo(String codigo) {
        return repository.existsByCodigo(codigo);
    }

    private TipoVehiculo toDomain(TipoVehiculoJdbcEntity e) {
        return TipoVehiculo.rehydrate(e.tipoVehiculoId(), e.codigo(), e.nombre(),
                CategoriaVehiculo.desde(e.categoria()), e.activo());
    }
}

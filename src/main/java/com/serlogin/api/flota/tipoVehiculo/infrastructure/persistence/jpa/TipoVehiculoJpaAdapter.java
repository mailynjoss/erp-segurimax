package com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jpa;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.CategoriaVehiculo;
import com.serlogin.api.flota.tipoVehiculo.application.out.TipoVehiculoRepositoryPort;
import com.serlogin.api.flota.tipoVehiculo.domain.TipoVehiculo;
import com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jpa.entity.TipoVehiculoJpaEntity;
import com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jpa.repository.TipoVehiculoJpaRepository;
import org.springframework.stereotype.Component;

import java.util.List;
import java.util.Optional;

/**
 * Implementa el puerto del catálogo de tipos con JPA (igual que los JpaAdapter de Kumbria). Por ahora solo
 * lee: escribir el catálogo es de SERLOGIN (política de la base) y el puerto aún no recibe el contexto de
 * plataforma; el catálogo lo siembra el DDL.
 */
@Component
public class TipoVehiculoJpaAdapter implements TipoVehiculoRepositoryPort {

    private final TipoVehiculoJpaRepository repository;

    public TipoVehiculoJpaAdapter(TipoVehiculoJpaRepository repository) {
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
        return repository.findAllByOrderByTipoVehiculoIdAsc().stream().map(this::toDomain).toList();
    }

    // Verifica si ya existe un tipo con ese código.
    @Override
    public boolean existsByCodigo(String codigo) {
        return repository.existsByCodigo(codigo);
    }

    private TipoVehiculo toDomain(TipoVehiculoJpaEntity e) {
        return TipoVehiculo.rehydrate(e.getTipoVehiculoId(), e.getCodigo(), e.getNombre(),
                CategoriaVehiculo.desde(e.getCategoria()), e.isActivo());
    }
}

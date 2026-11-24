package com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jdbc.entity;

/** Una fila de flota.tipo_vehiculo tal como está en la base. La categoría llega como texto del DDL. */
public record TipoVehiculoJdbcEntity(
        Long tipoVehiculoId,
        String codigo,
        String nombre,
        String categoria,
        boolean activo
) {
}

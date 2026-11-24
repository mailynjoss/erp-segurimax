package com.serlogin.api.flota.vehiculo.infrastructure.persistence.jdbc.entity;

import java.time.OffsetDateTime;

/**
 * Una fila de flota.vehiculo tal como está en la base (equivale a la entidad JPA de Kumbria, sin JPA).
 * Solo las columnas de este dominio; el GPS es del dominio de rastreo. No lleva reglas: eso es del dominio.
 */
public record VehiculoJdbcEntity(
        Long vehiculoId,
        long orgId,
        long tipoVehiculoId,
        String placa,
        Integer numeroUnidad,
        String color,
        String marca,
        String modelo,
        Integer anio,
        String chasis,
        String motor,
        Integer cilindraje,
        int kmActuales,
        String estado,
        OffsetDateTime deletedAt
) {

    public VehiculoJdbcEntity conId(Long id) {
        return new VehiculoJdbcEntity(id, orgId, tipoVehiculoId, placa, numeroUnidad, color, marca, modelo, anio,
                chasis, motor, cilindraje, kmActuales, estado, deletedAt);
    }
}

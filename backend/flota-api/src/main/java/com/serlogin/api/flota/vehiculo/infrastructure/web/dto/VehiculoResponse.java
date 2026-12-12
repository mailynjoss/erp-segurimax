package com.serlogin.api.flota.vehiculo.infrastructure.web.dto;

import com.serlogin.api.flota.vehiculo.domain.Vehiculo;

import java.time.Instant;

/** Lo que la API entrega de un vehículo. Sin datos de GPS: son del dominio de rastreo. */
public record VehiculoResponse(
        Long id,
        Long orgId,
        Long tipoVehiculoId,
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
        Instant fechaBaja
) {

    public static VehiculoResponse fromDomain(Vehiculo vehiculo) {
        Vehiculo.Ficha ficha = vehiculo.getFicha();
        return new VehiculoResponse(
                vehiculo.getVehiculoId(),
                vehiculo.getOrgId(),
                vehiculo.getTipoVehiculoId(),
                vehiculo.getPlaca(),
                ficha.numeroUnidad(),
                ficha.color(),
                ficha.marca(),
                ficha.modelo(),
                ficha.anio(),
                ficha.chasis(),
                ficha.motor(),
                ficha.cilindraje(),
                vehiculo.getKmActuales(),
                vehiculo.getEstado().valorDdl(),
                vehiculo.getDeletedAt()
        );
    }
}

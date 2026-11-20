package com.serlogin.api.flota.vehiculo.domain;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;

public class Vehiculo {

    private final long orgId;
    private final long tipoVehiculoId;
    private final String placa;
    private int kmActuales;
    private EstadoVehiculo estado;

    private Vehiculo(long orgId, long tipoVehiculoId, String placa) {
        this.orgId = orgId;
        this.tipoVehiculoId = tipoVehiculoId;
        this.placa = placa;
        this.kmActuales = 0;
        this.estado = EstadoVehiculo.OPERATIVO;
    }

    public static Vehiculo registrar(long orgId, long tipoVehiculoId, String placa) {
        if (placa == null || placa.isBlank()) {
            throw new IllegalArgumentException("La placa es obligatoria");
        }
        return new Vehiculo(orgId, tipoVehiculoId, placa.trim().toUpperCase());
    }

    public long getOrgId() {
        return orgId;
    }

    public long getTipoVehiculoId() {
        return tipoVehiculoId;
    }

    public String getPlaca() {
        return placa;
    }

    public int getKmActuales() {
        return kmActuales;
    }

    public EstadoVehiculo getEstado() {
        return estado;
    }
}
package com.serlogin.api.flota.vehiculo.domain;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;

public class Vehiculo {

    private static final int ANIO_MINIMO = 1900;
    private static final int ANIO_MAXIMO = 2100;

    private final long orgId;
    private final long tipoVehiculoId;
    private final String placa;
    private final Integer anio;
    private final Integer cilindraje;
    private int kmActuales;
    private EstadoVehiculo estado;

    private Vehiculo(long orgId, long tipoVehiculoId, String placa, Integer anio, Integer cilindraje) {
        this.orgId = orgId;
        this.tipoVehiculoId = tipoVehiculoId;
        this.placa = placa;
        this.anio = anio;
        this.cilindraje = cilindraje;
        this.kmActuales = 0;
        this.estado = EstadoVehiculo.OPERATIVO;
    }

    public static Vehiculo registrar(long orgId, long tipoVehiculoId, String placa, Integer anio, Integer cilindraje) {
        if (placa == null || placa.isBlank()) {
            throw new IllegalArgumentException("La placa es obligatoria");
        }

        if (anio != null && (anio < ANIO_MINIMO || anio > ANIO_MAXIMO)) {
            throw new IllegalArgumentException(
                "El año debe estar entre " + ANIO_MINIMO + " y " + ANIO_MAXIMO);
        }
        
        if (cilindraje != null && cilindraje <= 0) {
            throw new IllegalArgumentException("El cilindraje debe ser mayor a 0");
        }
        return new Vehiculo(orgId, tipoVehiculoId, placa.trim().toUpperCase(), anio, cilindraje);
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
    
    public Integer getAnio() {
        return anio;
    }

    public Integer getCilindraje() {
        return cilindraje;
    }

    public int getKmActuales() {
        return kmActuales;
    }

    public EstadoVehiculo getEstado() {
        return estado;
    }
}
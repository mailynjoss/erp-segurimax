package com.serlogin.api.flota.vehiculo.domain;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoInvalidException;

import java.time.Instant;

/**
 * La unidad (flota.vehiculo). Inmutable: cada cambio devuelve un vehículo nuevo.
 * orgId es la cooperativa actual; solo cambia con el traslado que ejecuta SERLOGIN en la base.
 */
public class Vehiculo {

    private static final int ANIO_MINIMO = 1900;
    private static final int ANIO_MAXIMO = 2100;

    /** Datos descriptivos de la unidad. Todo opcional. */
    public record Ficha(Integer numeroUnidad, String color, String marca, String modelo,
                        Integer anio, String chasis, String motor, Integer cilindraje) {

        public static Ficha vacia() {
            return new Ficha(null, null, null, null, null, null, null, null);
        }
    }

    private final Long vehiculoId;
    private final long orgId;
    private final long tipoVehiculoId;
    private final String placa;
    private final Ficha ficha;
    private final int kmActuales;
    private final EstadoVehiculo estado;
    private final Instant deletedAt;

    private Vehiculo(Long vehiculoId, long orgId, long tipoVehiculoId, String placa, Ficha ficha,
                     int kmActuales, EstadoVehiculo estado, Instant deletedAt) {
        if (vehiculoId != null && vehiculoId <= 0) {
            throw VehiculoInvalidException.invalidId(vehiculoId);
        }
        if (orgId <= 0) {
            throw VehiculoInvalidException.invalidId(orgId);
        }
        if (tipoVehiculoId <= 0) {
            throw VehiculoInvalidException.invalidId(tipoVehiculoId);
        }
        if (placa == null || placa.isBlank()) {
            throw VehiculoInvalidException.requiredField("placa");
        }
        if (estado == null) {
            throw VehiculoInvalidException.requiredField("estado");
        }
        if (kmActuales < 0) {
            throw VehiculoInvalidException.kmNegativo(kmActuales);
        }
        // Regla 3: baja si y solo si hay fecha de baja.
        if ((estado == EstadoVehiculo.BAJA) != (deletedAt != null)) {
            throw VehiculoInvalidException.bajaInconsistente();
        }
        Ficha f = ficha == null ? Ficha.vacia() : ficha;
        if (f.anio() != null && (f.anio() < ANIO_MINIMO || f.anio() > ANIO_MAXIMO)) {
            throw VehiculoInvalidException.anioFueraDeRango(ANIO_MINIMO, ANIO_MAXIMO);
        }
        if (f.cilindraje() != null && f.cilindraje() <= 0) {
            throw VehiculoInvalidException.cilindrajeInvalido();
        }

        this.vehiculoId = vehiculoId;
        this.orgId = orgId;
        this.tipoVehiculoId = tipoVehiculoId;
        this.placa = placa.trim().toUpperCase();
        this.ficha = new Ficha(f.numeroUnidad(), limpiar(f.color()), limpiar(f.marca()), limpiar(f.modelo()),
                f.anio(), limpiar(f.chasis()), limpiar(f.motor()), f.cilindraje());
        this.kmActuales = kmActuales;
        this.estado = estado;
        this.deletedAt = deletedAt;
    }

    private static String limpiar(String texto) {
        return texto == null || texto.isBlank() ? null : texto.trim();
    }

    /** Un vehículo nuevo nace operativo, con 0 km y sin id (lo genera la base). */
    public static Vehiculo registrar(long orgId, long tipoVehiculoId, String placa, Ficha ficha) {
        return new Vehiculo(null, orgId, tipoVehiculoId, placa, ficha, 0, EstadoVehiculo.OPERATIVO, null);
    }

    public static Vehiculo registrar(long orgId, long tipoVehiculoId, String placa, Integer anio, Integer cilindraje) {
        return registrar(orgId, tipoVehiculoId, placa,
                new Ficha(null, null, null, null, anio, null, null, cilindraje));
    }

    /** Reconstruye un vehículo ya guardado (lo usan los adaptadores de persistencia). */
    public static Vehiculo rehydrate(Long vehiculoId, long orgId, long tipoVehiculoId, String placa, Ficha ficha,
                                     int kmActuales, EstadoVehiculo estado, Instant deletedAt) {
        return new Vehiculo(vehiculoId, orgId, tipoVehiculoId, placa, ficha, kmActuales, estado, deletedAt);
    }

    public Vehiculo conId(Long nuevoId) {
        return rehydrate(nuevoId, orgId, tipoVehiculoId, placa, ficha, kmActuales, estado, deletedAt);
    }

    /** Regla 1: el kilometraje nunca retrocede. Igual al actual es válido (misma lectura). */
    public Vehiculo actualizarKm(int nuevoKm) {
        exigirActivo();
        if (nuevoKm < 0) {
            throw VehiculoInvalidException.kmNegativo(nuevoKm);
        }
        if (nuevoKm < kmActuales) {
            throw VehiculoInvalidException.kmNoPuedeBajar(placa, kmActuales, nuevoKm);
        }
        return rehydrate(vehiculoId, orgId, tipoVehiculoId, placa, ficha, nuevoKm, estado, deletedAt);
    }

    /** Operativo, taller o no operativa. La baja tiene su propio método. */
    public Vehiculo cambiarEstado(EstadoVehiculo nuevo) {
        exigirActivo();
        if (nuevo == null) {
            throw VehiculoInvalidException.requiredField("estado");
        }
        if (nuevo == EstadoVehiculo.BAJA) {
            throw VehiculoInvalidException.bajaSoloConDarDeBaja();
        }
        if (nuevo == estado) {
            throw VehiculoInvalidException.mismoEstado(estado);
        }
        return rehydrate(vehiculoId, orgId, tipoVehiculoId, placa, ficha, kmActuales, nuevo, deletedAt);
    }

    /** Regla 3: baja ⇔ fecha de baja. Es definitiva: la base no admite cambios después. */
    public Vehiculo darDeBaja(Instant cuando) {
        exigirActivo();
        if (cuando == null) {
            throw VehiculoInvalidException.requiredField("fecha de baja");
        }
        return rehydrate(vehiculoId, orgId, tipoVehiculoId, placa, ficha, kmActuales, EstadoVehiculo.BAJA, cuando);
    }

    private void exigirActivo() {
        if (estado == EstadoVehiculo.BAJA) {
            throw VehiculoInvalidException.dadoDeBaja(placa);
        }
    }

    public Long getVehiculoId() {
        return vehiculoId;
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

    public Ficha getFicha() {
        return ficha;
    }

    public Integer getNumeroUnidad() {
        return ficha.numeroUnidad();
    }

    public Integer getAnio() {
        return ficha.anio();
    }

    public Integer getCilindraje() {
        return ficha.cilindraje();
    }

    public int getKmActuales() {
        return kmActuales;
    }

    public EstadoVehiculo getEstado() {
        return estado;
    }

    public Instant getDeletedAt() {
        return deletedAt;
    }

    public boolean estaDeBaja() {
        return estado == EstadoVehiculo.BAJA;
    }
}

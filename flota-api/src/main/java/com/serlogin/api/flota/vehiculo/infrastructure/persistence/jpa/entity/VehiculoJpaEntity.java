package com.serlogin.api.flota.vehiculo.infrastructure.persistence.jpa.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import java.time.Instant;

/**
 * Mapea flota.vehiculo, solo con las columnas de este dominio (el GPS es del dominio de rastreo).
 * org_id y placa son updatable = false: la cooperativa solo cambia con flota.trasladar_vehiculo() y la
 * placa no se edita. No lleva reglas de negocio: eso es del dominio.
 */
@Entity
@Table(schema = "flota", name = "vehiculo")
public class VehiculoJpaEntity {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "vehiculo_id")
    private Long vehiculoId;

    @Column(name = "org_id", nullable = false, updatable = false)
    private long orgId;

    @Column(name = "tipo_vehiculo_id", nullable = false)
    private long tipoVehiculoId;

    @Column(name = "placa", nullable = false, updatable = false)
    private String placa;

    @Column(name = "numero_unidad")
    private Integer numeroUnidad;

    @Column(name = "color")
    private String color;

    @Column(name = "marca")
    private String marca;

    @Column(name = "modelo")
    private String modelo;

    @Column(name = "anio")
    private Integer anio;

    @Column(name = "chasis")
    private String chasis;

    @Column(name = "motor")
    private String motor;

    @Column(name = "cilindraje")
    private Integer cilindraje;

    @Column(name = "km_actuales", nullable = false)
    private int kmActuales;

    @Column(name = "estado", nullable = false)
    private String estado;

    @Column(name = "deleted_at")
    private Instant deletedAt;

    protected VehiculoJpaEntity() {
        // lo exige JPA
    }

    public VehiculoJpaEntity(Long vehiculoId, long orgId, long tipoVehiculoId, String placa, Integer numeroUnidad,
                             String color, String marca, String modelo, Integer anio, String chasis, String motor,
                             Integer cilindraje, int kmActuales, String estado, Instant deletedAt) {
        this.vehiculoId = vehiculoId;
        this.orgId = orgId;
        this.tipoVehiculoId = tipoVehiculoId;
        this.placa = placa;
        this.numeroUnidad = numeroUnidad;
        this.color = color;
        this.marca = marca;
        this.modelo = modelo;
        this.anio = anio;
        this.chasis = chasis;
        this.motor = motor;
        this.cilindraje = cilindraje;
        this.kmActuales = kmActuales;
        this.estado = estado;
        this.deletedAt = deletedAt;
    }

    /** Copia los datos que pueden cambiar (no org_id ni placa). Lo usa el adaptador al actualizar. */
    public void actualizarDesde(VehiculoJpaEntity otro) {
        this.tipoVehiculoId = otro.tipoVehiculoId;
        this.numeroUnidad = otro.numeroUnidad;
        this.color = otro.color;
        this.marca = otro.marca;
        this.modelo = otro.modelo;
        this.anio = otro.anio;
        this.chasis = otro.chasis;
        this.motor = otro.motor;
        this.cilindraje = otro.cilindraje;
        this.kmActuales = otro.kmActuales;
        this.estado = otro.estado;
        this.deletedAt = otro.deletedAt;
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

    public Integer getNumeroUnidad() {
        return numeroUnidad;
    }

    public String getColor() {
        return color;
    }

    public String getMarca() {
        return marca;
    }

    public String getModelo() {
        return modelo;
    }

    public Integer getAnio() {
        return anio;
    }

    public String getChasis() {
        return chasis;
    }

    public String getMotor() {
        return motor;
    }

    public Integer getCilindraje() {
        return cilindraje;
    }

    public int getKmActuales() {
        return kmActuales;
    }

    public String getEstado() {
        return estado;
    }

    public Instant getDeletedAt() {
        return deletedAt;
    }
}

package com.serlogin.api.flota.agencia.infrastructure.persistence.jpa.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

import java.math.BigDecimal;

/**
 * Mapea flota.agencia. org_id es updatable = false: una agencia no cambia de cooperativa. La latitud y la
 * longitud son NUMERIC(9,6) en la base (BigDecimal aquí). created_at y updated_at los maneja la base. No lleva
 * reglas de negocio: eso es del dominio.
 */
@Entity
@Table(schema = "flota", name = "agencia")
public class AgenciaJpaEntity {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "agencia_id")
    private Long agenciaId;

    @Column(name = "org_id", nullable = false, updatable = false)
    private long orgId;

    @Column(name = "nombre", nullable = false)
    private String nombre;

    @Column(name = "direccion")
    private String direccion;

    @Column(name = "ciudad")
    private String ciudad;

    @Column(name = "provincia")
    private String provincia;

    @Column(name = "lat", precision = 9, scale = 6)
    private BigDecimal lat;

    @Column(name = "lon", precision = 9, scale = 6)
    private BigDecimal lon;

    @Column(name = "activo", nullable = false)
    private boolean activo;

    protected AgenciaJpaEntity() {
        // lo exige JPA
    }

    public AgenciaJpaEntity(Long agenciaId, long orgId, String nombre, String direccion, String ciudad,
                            String provincia, BigDecimal lat, BigDecimal lon, boolean activo) {
        this.agenciaId = agenciaId;
        this.orgId = orgId;
        this.nombre = nombre;
        this.direccion = direccion;
        this.ciudad = ciudad;
        this.provincia = provincia;
        this.lat = lat;
        this.lon = lon;
        this.activo = activo;
    }

    /** Copia los datos que pueden cambiar; el id y la cooperativa no. */
    public void actualizarDesde(AgenciaJpaEntity otra) {
        this.nombre = otra.nombre;
        this.direccion = otra.direccion;
        this.ciudad = otra.ciudad;
        this.provincia = otra.provincia;
        this.lat = otra.lat;
        this.lon = otra.lon;
        this.activo = otra.activo;
    }

    public Long getAgenciaId() {
        return agenciaId;
    }

    public long getOrgId() {
        return orgId;
    }

    public String getNombre() {
        return nombre;
    }

    public String getDireccion() {
        return direccion;
    }

    public String getCiudad() {
        return ciudad;
    }

    public String getProvincia() {
        return provincia;
    }

    public BigDecimal getLat() {
        return lat;
    }

    public BigDecimal getLon() {
        return lon;
    }

    public boolean isActivo() {
        return activo;
    }
}

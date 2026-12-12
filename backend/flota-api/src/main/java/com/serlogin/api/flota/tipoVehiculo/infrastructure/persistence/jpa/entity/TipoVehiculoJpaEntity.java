package com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jpa.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/** Mapea flota.tipo_vehiculo, el catálogo global (sin organización). La categoría es el texto del DDL. */
@Entity
@Table(schema = "flota", name = "tipo_vehiculo")
public class TipoVehiculoJpaEntity {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "tipo_vehiculo_id")
    private Long tipoVehiculoId;

    @Column(name = "codigo", nullable = false)
    private String codigo;

    @Column(name = "nombre", nullable = false)
    private String nombre;

    @Column(name = "categoria", nullable = false)
    private String categoria;

    @Column(name = "activo", nullable = false)
    private boolean activo;

    protected TipoVehiculoJpaEntity() {
        // lo exige JPA
    }

    public TipoVehiculoJpaEntity(Long tipoVehiculoId, String codigo, String nombre, String categoria, boolean activo) {
        this.tipoVehiculoId = tipoVehiculoId;
        this.codigo = codigo;
        this.nombre = nombre;
        this.categoria = categoria;
        this.activo = activo;
    }

    public Long getTipoVehiculoId() {
        return tipoVehiculoId;
    }

    public String getCodigo() {
        return codigo;
    }

    public String getNombre() {
        return nombre;
    }

    public String getCategoria() {
        return categoria;
    }

    public boolean isActivo() {
        return activo;
    }
}

package com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import org.hibernate.annotations.Immutable;

/**
 * Mapea la vista registry.v_cooperativa (las organizaciones de tipo 'cliente'). Es de solo lectura: la réplica
 * la escribe SERLOGIN al sincronizar desde central, no esta API. El estado es el texto del DDL.
 */
@Entity
@Immutable
@Table(schema = "registry", name = "v_cooperativa")
public class CooperativaJpaEntity {

    @Id
    @Column(name = "org_id")
    private Long orgId;

    @Column(name = "slug", nullable = false)
    private String slug;

    @Column(name = "nombre", nullable = false)
    private String nombre;

    @Column(name = "estado", nullable = false)
    private String estado;

    protected CooperativaJpaEntity() {
        // lo exige JPA
    }

    public Long getOrgId() {
        return orgId;
    }

    public String getSlug() {
        return slug;
    }

    public String getNombre() {
        return nombre;
    }

    public String getEstado() {
        return estado;
    }
}

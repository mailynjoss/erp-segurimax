package com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.PostLoad;
import jakarta.persistence.PostPersist;
import jakarta.persistence.Table;
import jakarta.persistence.Transient;
import org.springframework.data.domain.Persistable;

import java.time.Instant;

/**
 * Mapea la tabla registry.organizacion para ESCRIBIR cooperativas (tipo 'cliente'); leer se hace por la vista
 * registry.v_cooperativa (CooperativaJpaEntity). El org_id lo da central, no se genera aquí: por eso implementa
 * Persistable, para que guardar una cooperativa nueva sea siempre un INSERT y nunca pise una existente.
 */
@Entity
@Table(schema = "registry", name = "organizacion")
public class OrganizacionJpaEntity implements Persistable<Long> {

    private static final String TIPO_COOPERATIVA = "cliente";

    @Id
    @Column(name = "org_id")
    private Long orgId;

    @Column(name = "slug", nullable = false)
    private String slug;

    @Column(name = "nombre", nullable = false)
    private String nombre;

    @Column(name = "tipo", nullable = false, updatable = false)
    private String tipo;

    @Column(name = "estado", nullable = false)
    private String estado;

    @Column(name = "deleted_at")
    private Instant deletedAt;

    @Transient
    private boolean nueva;

    protected OrganizacionJpaEntity() {
        // lo exige JPA
    }

    /** Una cooperativa nueva (tipo 'cliente'), que aún no está en la base. */
    public static OrganizacionJpaEntity nuevaCooperativa(Long orgId, String slug, String nombre, String estado) {
        OrganizacionJpaEntity e = new OrganizacionJpaEntity();
        e.orgId = orgId;
        e.slug = slug;
        e.nombre = nombre;
        e.tipo = TIPO_COOPERATIVA;
        e.estado = estado;
        e.nueva = true;
        return e;
    }

    /** El estado nuevo; la baja lleva su fecha (libera el slug) y los demás estados no. */
    public void cambiarEstado(String estadoNuevo, Instant dadaDeBajaEn) {
        this.estado = estadoNuevo;
        this.deletedAt = dadaDeBajaEn;
    }

    @Override
    public Long getId() {
        return orgId;
    }

    @Override
    public boolean isNew() {
        return nueva;
    }

    @PostLoad
    @PostPersist
    void marcarComoExistente() {
        this.nueva = false;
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

    public Instant getDeletedAt() {
        return deletedAt;
    }
}

package com.serlogin.api.flota.trasladoVehiculo.infrastructure.persistence.jpa.entity;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import org.hibernate.annotations.Immutable;

import java.time.LocalDate;

/**
 * Mapea flota.traslado_vehiculo solo para leer: es @Immutable porque el traslado lo escribe únicamente la función
 * flota.trasladar_vehiculo() de la base, nunca la API. No lleva reglas de negocio: eso es del dominio.
 */
@Entity
@Immutable
@Table(schema = "flota", name = "traslado_vehiculo")
public class TrasladoVehiculoJpaEntity {

    @Id
    @Column(name = "traslado_id")
    private Long trasladoId;

    @Column(name = "vehiculo_id", nullable = false)
    private long vehiculoId;

    @Column(name = "org_origen_id", nullable = false)
    private long orgOrigenId;

    @Column(name = "org_destino_id", nullable = false)
    private long orgDestinoId;

    @Column(name = "fecha_efectiva", nullable = false)
    private LocalDate fechaEfectiva;

    @Column(name = "km_al_traslado", nullable = false)
    private int kmAlTraslado;

    @Column(name = "motivo", nullable = false)
    private String motivo;

    @Column(name = "estado", nullable = false)
    private String estado;

    @Column(name = "solicitado_por")
    private Long solicitadoPor;

    protected TrasladoVehiculoJpaEntity() {
        // lo exige JPA
    }

    public Long getTrasladoId() {
        return trasladoId;
    }

    public long getVehiculoId() {
        return vehiculoId;
    }

    public long getOrgOrigenId() {
        return orgOrigenId;
    }

    public long getOrgDestinoId() {
        return orgDestinoId;
    }

    public LocalDate getFechaEfectiva() {
        return fechaEfectiva;
    }

    public int getKmAlTraslado() {
        return kmAlTraslado;
    }

    public String getMotivo() {
        return motivo;
    }

    public String getEstado() {
        return estado;
    }

    public Long getSolicitadoPor() {
        return solicitadoPor;
    }
}

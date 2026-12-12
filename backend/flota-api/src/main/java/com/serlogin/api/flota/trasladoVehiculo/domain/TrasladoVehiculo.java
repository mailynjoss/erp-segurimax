package com.serlogin.api.flota.trasladoVehiculo.domain;

import com.serlogin.api.flota.shared.domain.catalog.trasladoVehiculo.EstadoTraslado;
import com.serlogin.api.flota.shared.domain.validation.Textos;
import com.serlogin.api.flota.trasladoVehiculo.domain.exceptions.TrasladoVehiculoInvalidException;

import java.time.LocalDate;

/**
 * El trámite que pasó una moto de una cooperativa a otra. La API solo lo consulta: lo escribe la función
 * flota.trasladar_vehiculo() de la base, que mueve la moto, cierra la asignación y deja el historial. Por eso
 * no hay "registrar" ni cambios: el traslado es inmutable y solo se reconstruye con rehydrate.
 */
public class TrasladoVehiculo {

    private final long trasladoId;
    private final long vehiculoId;
    private final long orgOrigenId;
    private final long orgDestinoId;
    private final LocalDate fechaEfectiva;
    private final int kmAlTraslado;
    private final String motivo;
    private final EstadoTraslado estado;
    private final Long solicitadoPor;

    private TrasladoVehiculo(long trasladoId, long vehiculoId, long orgOrigenId, long orgDestinoId,
                             LocalDate fechaEfectiva, int kmAlTraslado, String motivo, EstadoTraslado estado,
                             Long solicitadoPor) {
        if (trasladoId <= 0) {
            throw TrasladoVehiculoInvalidException.invalidId("trasladoId", trasladoId);
        }
        if (vehiculoId <= 0) {
            throw TrasladoVehiculoInvalidException.invalidId("vehiculoId", vehiculoId);
        }
        if (orgOrigenId <= 0) {
            throw TrasladoVehiculoInvalidException.invalidId("orgOrigenId", orgOrigenId);
        }
        if (orgDestinoId <= 0) {
            throw TrasladoVehiculoInvalidException.invalidId("orgDestinoId", orgDestinoId);
        }
        if (orgDestinoId == orgOrigenId) {
            throw TrasladoVehiculoInvalidException.origenYDestinoIguales(orgOrigenId);
        }
        if (fechaEfectiva == null) {
            throw TrasladoVehiculoInvalidException.requiredField("fechaEfectiva");
        }
        if (kmAlTraslado < 0) {
            throw TrasladoVehiculoInvalidException.kmNegativo(kmAlTraslado);
        }
        String motivoLimpio = Textos.opcional(motivo);
        if (motivoLimpio == null) {
            throw TrasladoVehiculoInvalidException.requiredField("motivo");
        }
        if (estado == null) {
            throw TrasladoVehiculoInvalidException.requiredField("estado");
        }
        if (solicitadoPor != null && solicitadoPor <= 0) {
            throw TrasladoVehiculoInvalidException.invalidId("solicitadoPor", solicitadoPor);
        }
        this.trasladoId = trasladoId;
        this.vehiculoId = vehiculoId;
        this.orgOrigenId = orgOrigenId;
        this.orgDestinoId = orgDestinoId;
        this.fechaEfectiva = fechaEfectiva;
        this.kmAlTraslado = kmAlTraslado;
        this.motivo = motivoLimpio;
        this.estado = estado;
        this.solicitadoPor = solicitadoPor;
    }

    /** Reconstruye un traslado ya guardado en la base. */
    public static TrasladoVehiculo rehydrate(long trasladoId, long vehiculoId, long orgOrigenId, long orgDestinoId,
                                             LocalDate fechaEfectiva, int kmAlTraslado, String motivo,
                                             EstadoTraslado estado, Long solicitadoPor) {
        return new TrasladoVehiculo(trasladoId, vehiculoId, orgOrigenId, orgDestinoId, fechaEfectiva,
                kmAlTraslado, motivo, estado, solicitadoPor);
    }

    public long getTrasladoId() {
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

    public EstadoTraslado getEstado() {
        return estado;
    }

    public Long getSolicitadoPor() {
        return solicitadoPor;
    }
}

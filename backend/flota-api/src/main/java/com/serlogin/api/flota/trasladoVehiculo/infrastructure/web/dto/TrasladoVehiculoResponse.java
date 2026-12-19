package com.serlogin.api.flota.trasladoVehiculo.infrastructure.web.dto;

import com.serlogin.api.flota.trasladoVehiculo.domain.TrasladoVehiculo;

import java.time.LocalDate;

/** Lo que la API entrega de un traslado. El estado va como en la base: solicitado, ejecutado o anulado. */
public record TrasladoVehiculoResponse(
        long id,
        long vehiculoId,
        long cooperativaOrigenId,
        long cooperativaDestinoId,
        LocalDate fechaEfectiva,
        int kmAlTraslado,
        String motivo,
        String estado,
        Long solicitadoPor
) {
    public static TrasladoVehiculoResponse fromDomain(TrasladoVehiculo t) {
        return new TrasladoVehiculoResponse(t.getTrasladoId(), t.getVehiculoId(), t.getOrgOrigenId(),
                t.getOrgDestinoId(), t.getFechaEfectiva(), t.getKmAlTraslado(), t.getMotivo(),
                t.getEstado().valorDdl(), t.getSolicitadoPor());
    }
}

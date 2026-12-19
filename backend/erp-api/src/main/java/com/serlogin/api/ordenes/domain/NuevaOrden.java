package com.serlogin.api.ordenes.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.flota.shared.domain.validation.Textos;

/**
 * Apertura de una orden de trabajo sobre una moto. El técnico es quien la abre (o el indicado por un supervisor) y los
 * repuestos salen de su maleta. La base comprueba el resto al insertar: que la maleta sea del técnico, que la moto no
 * esté de baja ni en otra orden abierta, y que el kilometraje no retroceda; y pasa la moto a "taller".
 */
public record NuevaOrden(long vehiculoId, long tipoServicioId, int kmApertura, Long tecnicoId, Long maletaId,
                         Long conductorId, String tecnicoExterno, String observacion) {

    public NuevaOrden {
        if (vehiculoId <= 0) {
            throw ValidationException.required("vehículo");
        }
        if (tipoServicioId <= 0) {
            throw ValidationException.required("tipo de servicio");
        }
        if (kmApertura < 0) {
            throw new ValidationException("El kilometraje de apertura no puede ser negativo");
        }
        tecnicoExterno = Textos.opcional(tecnicoExterno);
        observacion = Textos.opcional(observacion);
    }
}

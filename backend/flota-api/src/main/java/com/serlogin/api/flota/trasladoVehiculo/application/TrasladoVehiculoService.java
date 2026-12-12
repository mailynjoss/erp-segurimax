package com.serlogin.api.flota.trasladoVehiculo.application;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.validation.Textos;
import com.serlogin.api.flota.trasladoVehiculo.application.in.ManageTrasladoVehiculoUseCase;
import com.serlogin.api.flota.trasladoVehiculo.application.in.command.TrasladarVehiculoCommand;
import com.serlogin.api.flota.trasladoVehiculo.application.out.TrasladoVehiculoRepositoryPort;
import com.serlogin.api.flota.trasladoVehiculo.domain.TrasladoVehiculo;
import com.serlogin.api.flota.trasladoVehiculo.domain.exceptions.TrasladoNotFoundException;
import com.serlogin.api.flota.trasladoVehiculo.domain.exceptions.TrasladoVehiculoInvalidException;

import java.time.Clock;
import java.time.LocalDate;
import java.util.List;

public class TrasladoVehiculoService implements ManageTrasladoVehiculoUseCase {

    private final TrasladoVehiculoRepositoryPort traslados;
    private final Clock reloj;

    public TrasladoVehiculoService(TrasladoVehiculoRepositoryPort traslados, Clock reloj) {
        this.traslados = traslados;
        this.reloj = reloj;
    }

    @Override
    public TrasladoVehiculo trasladar(TrasladarVehiculoCommand c) {
        // Solo SERLOGIN traslada, igual que registrar y dar de baja.
        c.contexto().exigirPlataforma("trasladar un vehículo");
        if (c.vehiculoId() <= 0) {
            throw TrasladoVehiculoInvalidException.invalidId("vehiculoId", c.vehiculoId());
        }
        if (c.cooperativaDestinoId() <= 0) {
            throw TrasladoVehiculoInvalidException.invalidId("cooperativaDestinoId", c.cooperativaDestinoId());
        }
        String motivo = Textos.opcional(c.motivo());
        if (motivo == null) {
            throw TrasladoVehiculoInvalidException.requiredField("motivo");
        }
        // Sin fecha, el traslado es de hoy; una fecha futura no vale.
        LocalDate hoy = LocalDate.now(reloj);
        LocalDate fecha = c.fechaEfectiva() == null ? hoy : c.fechaEfectiva();
        if (fecha.isAfter(hoy)) {
            throw TrasladoVehiculoInvalidException.fechaFutura(fecha);
        }
        // Que la moto exista, no esté de baja o no tenga órdenes abiertas lo decide la base, que es la autoridad.
        return traslados.trasladar(c.contexto(), c.vehiculoId(), c.cooperativaDestinoId(), fecha, motivo);
    }

    @Override
    public TrasladoVehiculo getById(Contexto contexto, long trasladoId) {
        return traslados.findById(contexto, trasladoId)
                .orElseThrow(() -> TrasladoNotFoundException.byId(trasladoId));
    }

    @Override
    public List<TrasladoVehiculo> listByVehiculo(Contexto contexto, long vehiculoId) {
        return traslados.findByVehiculo(contexto, vehiculoId);
    }
}

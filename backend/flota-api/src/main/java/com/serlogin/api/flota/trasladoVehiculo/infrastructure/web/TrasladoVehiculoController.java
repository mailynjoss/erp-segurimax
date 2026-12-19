package com.serlogin.api.flota.trasladoVehiculo.infrastructure.web;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoResolver;
import com.serlogin.api.flota.trasladoVehiculo.application.in.ManageTrasladoVehiculoUseCase;
import com.serlogin.api.flota.trasladoVehiculo.application.in.command.TrasladarVehiculoCommand;
import com.serlogin.api.flota.trasladoVehiculo.domain.TrasladoVehiculo;
import com.serlogin.api.flota.trasladoVehiculo.infrastructure.web.dto.TrasladoVehiculoRequest;
import com.serlogin.api.flota.trasladoVehiculo.infrastructure.web.dto.TrasladoVehiculoResponse;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.net.URI;
import java.util.List;

/**
 * Quién actúa sale de la autenticación (ContextoResolver), nunca del cuerpo. Solo SERLOGIN traslada (403 para una
 * cooperativa). El traslado lo ven sus dos cooperativas y SERLOGIN; para cualquier otra es 404, igual que si no
 * existiera. No hay PUT ni DELETE: un traslado no se edita ni se borra.
 */
@RestController
@RequestMapping("/api/flota/traslado")
public class TrasladoVehiculoController {

    private final ManageTrasladoVehiculoUseCase useCase;
    private final ContextoResolver contextoResolver;

    public TrasladoVehiculoController(ManageTrasladoVehiculoUseCase useCase, ContextoResolver contextoResolver) {
        this.useCase = useCase;
        this.contextoResolver = contextoResolver;
    }

    @PostMapping
    public ResponseEntity<TrasladoVehiculoResponse> trasladar(@RequestBody TrasladoVehiculoRequest request,
                                                              HttpServletRequest http) {
        Contexto contexto = contextoResolver.resolver(http);
        TrasladoVehiculo traslado = useCase.trasladar(new TrasladarVehiculoCommand(contexto,
                requerido(request.vehiculoId(), "vehiculoId"),
                requerido(request.cooperativaDestinoId(), "cooperativaDestinoId"),
                request.fechaEfectiva(), request.motivo()));
        return ResponseEntity.created(URI.create("/api/flota/traslado/" + traslado.getTrasladoId()))
                .body(TrasladoVehiculoResponse.fromDomain(traslado));
    }

    @GetMapping("/{id}")
    public TrasladoVehiculoResponse getById(@PathVariable long id, HttpServletRequest http) {
        return TrasladoVehiculoResponse.fromDomain(useCase.getById(contextoResolver.resolver(http), id));
    }

    /** Los traslados de una moto, el más reciente primero. */
    @GetMapping
    public List<TrasladoVehiculoResponse> getByVehiculo(@RequestParam(required = false) Long vehiculoId,
                                                        HttpServletRequest http) {
        return useCase.listByVehiculo(contextoResolver.resolver(http), requerido(vehiculoId, "vehiculoId"))
                .stream()
                .map(TrasladoVehiculoResponse::fromDomain)
                .toList();
    }

    /** Un campo que falta es 400, no un NullPointerException (500) al pasarlo a long. */
    private static <T> T requerido(T valor, String campo) {
        if (valor == null) {
            throw ValidationException.required(campo);
        }
        return valor;
    }
}

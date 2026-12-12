package com.serlogin.api.flota.vehiculo.infrastructure.web;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoResolver;
import com.serlogin.api.flota.vehiculo.application.in.ManageVehiculoUseCase;
import com.serlogin.api.flota.vehiculo.application.in.command.RegisterVehiculoCommand;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;
import com.serlogin.api.flota.vehiculo.infrastructure.web.dto.VehiculoEstadoRequest;
import com.serlogin.api.flota.vehiculo.infrastructure.web.dto.VehiculoKmRequest;
import com.serlogin.api.flota.vehiculo.infrastructure.web.dto.VehiculoRequest;
import com.serlogin.api.flota.vehiculo.infrastructure.web.dto.VehiculoResponse;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.net.URI;
import java.util.List;

/**
 * La cooperativa sale de la autenticación (ContextoResolver), nunca de la ruta ni del cuerpo.
 * No hay DELETE: un vehículo no se borra, se da de baja.
 */
@RestController
@RequestMapping("/api/flota/vehiculo")
public class VehiculoController {

    private final ManageVehiculoUseCase useCase;
    private final ContextoResolver contextoResolver;

    public VehiculoController(ManageVehiculoUseCase useCase, ContextoResolver contextoResolver) {
        this.useCase = useCase;
        this.contextoResolver = contextoResolver;
    }

    @PostMapping
    public ResponseEntity<VehiculoResponse> register(@Valid @RequestBody VehiculoRequest request,
                                                     HttpServletRequest http) {
        Contexto contexto = contextoResolver.resolver(http);
        RegisterVehiculoCommand command = new RegisterVehiculoCommand(
                contexto,
                request.tipoVehiculoId(),
                request.placa(),
                request.numeroUnidad(),
                request.color(),
                request.marca(),
                request.modelo(),
                request.anio(),
                request.chasis(),
                request.motor(),
                request.cilindraje()
        );
        Vehiculo vehiculo = useCase.register(command);
        return ResponseEntity.created(URI.create("/api/flota/vehiculo/" + vehiculo.getVehiculoId()))
                .body(VehiculoResponse.fromDomain(vehiculo));
    }

    @GetMapping("/{id}")
    public VehiculoResponse getById(@PathVariable Long id, HttpServletRequest http) {
        return VehiculoResponse.fromDomain(useCase.getById(contextoResolver.resolver(http), id));
    }

    @GetMapping
    public List<VehiculoResponse> getAll(@RequestParam(defaultValue = "false") boolean incluirBajas,
                                         HttpServletRequest http) {
        return useCase.list(contextoResolver.resolver(http), incluirBajas)
                .stream()
                .map(VehiculoResponse::fromDomain)
                .toList();
    }

    @PatchMapping("/{id}/km")
    public VehiculoResponse updateKm(@PathVariable Long id,
                                     @Valid @RequestBody VehiculoKmRequest request,
                                     HttpServletRequest http) {
        return VehiculoResponse.fromDomain(useCase.updateKm(contextoResolver.resolver(http), id, request.km()));
    }

    @PatchMapping("/{id}/estado")
    public VehiculoResponse changeEstado(@PathVariable Long id,
                                         @Valid @RequestBody VehiculoEstadoRequest request,
                                         HttpServletRequest http) {
        EstadoVehiculo estado = EstadoVehiculo.desde(request.estado());
        return VehiculoResponse.fromDomain(useCase.changeEstado(contextoResolver.resolver(http), id, estado));
    }

    @PostMapping("/{id}/baja")
    public VehiculoResponse darDeBaja(@PathVariable Long id, HttpServletRequest http) {
        return VehiculoResponse.fromDomain(useCase.darDeBaja(contextoResolver.resolver(http), id));
    }
}

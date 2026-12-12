package com.serlogin.api.flota.agencia.infrastructure.web;

import com.serlogin.api.flota.agencia.application.in.ManageAgenciaUseCase;
import com.serlogin.api.flota.agencia.application.in.command.RegisterAgenciaCommand;
import com.serlogin.api.flota.agencia.application.in.command.UpdateAgenciaCommand;
import com.serlogin.api.flota.agencia.domain.Agencia;
import com.serlogin.api.flota.agencia.infrastructure.web.dto.AgenciaRequest;
import com.serlogin.api.flota.agencia.infrastructure.web.dto.AgenciaResponse;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoResolver;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.net.URI;
import java.util.List;

/**
 * Quién actúa sale de la autenticación (ContextoResolver), nunca de la ruta. Las agencias son de una cooperativa:
 * una cooperativa trabaja solo con las suyas; SERLOGIN indica la cooperativa (cooperativaId) al crear y al listar
 * (sin ella, 400). No hay DELETE: una agencia no se borra, se desactiva.
 */
@RestController
@RequestMapping("/api/flota/agencia")
public class AgenciaController {

    private final ManageAgenciaUseCase useCase;
    private final ContextoResolver contextoResolver;

    public AgenciaController(ManageAgenciaUseCase useCase, ContextoResolver contextoResolver) {
        this.useCase = useCase;
        this.contextoResolver = contextoResolver;
    }

    @PostMapping
    public ResponseEntity<AgenciaResponse> register(@RequestBody AgenciaRequest request, HttpServletRequest http) {
        Contexto contexto = contextoResolver.resolver(http);
        Agencia agencia = useCase.register(new RegisterAgenciaCommand(contexto, request.cooperativaId(),
                request.nombre(), request.direccion(), request.ciudad(), request.provincia(),
                request.lat(), request.lon()));
        return ResponseEntity.created(URI.create("/api/flota/agencia/" + agencia.getAgenciaId()))
                .body(AgenciaResponse.fromDomain(agencia));
    }

    @GetMapping
    public List<AgenciaResponse> getAll(@RequestParam(required = false) Long cooperativaId,
                                        @RequestParam(defaultValue = "false") boolean incluirInactivas,
                                        HttpServletRequest http) {
        return useCase.list(contextoResolver.resolver(http), cooperativaId, incluirInactivas)
                .stream()
                .map(AgenciaResponse::fromDomain)
                .toList();
    }

    @GetMapping("/{id}")
    public AgenciaResponse getById(@PathVariable Long id, HttpServletRequest http) {
        return AgenciaResponse.fromDomain(useCase.getById(contextoResolver.resolver(http), id));
    }

    /** Reemplaza los datos descriptivos: lo que no se envía queda vacío. La cooperativa no cambia. */
    @PutMapping("/{id}")
    public AgenciaResponse update(@PathVariable Long id, @RequestBody AgenciaRequest request,
                                  HttpServletRequest http) {
        Contexto contexto = contextoResolver.resolver(http);
        return AgenciaResponse.fromDomain(useCase.update(new UpdateAgenciaCommand(contexto, id, request.nombre(),
                request.direccion(), request.ciudad(), request.provincia(), request.lat(), request.lon())));
    }

    @PostMapping("/{id}/activar")
    public AgenciaResponse activate(@PathVariable Long id, HttpServletRequest http) {
        return AgenciaResponse.fromDomain(useCase.activate(contextoResolver.resolver(http), id));
    }

    @PostMapping("/{id}/desactivar")
    public AgenciaResponse deactivate(@PathVariable Long id, HttpServletRequest http) {
        return AgenciaResponse.fromDomain(useCase.deactivate(contextoResolver.resolver(http), id));
    }
}

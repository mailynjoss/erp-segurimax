package com.serlogin.api.flota.cooperativa.infrastructure.web;

import com.serlogin.api.flota.cooperativa.application.in.ManageCooperativaUseCase;
import com.serlogin.api.flota.cooperativa.application.in.command.RegisterCooperativaCommand;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.cooperativa.infrastructure.web.dto.CooperativaRequest;
import com.serlogin.api.flota.cooperativa.infrastructure.web.dto.CooperativaResponse;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoResolver;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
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
 * Quién actúa sale de la autenticación (ContextoResolver), nunca de la ruta ni del cuerpo. Leer: SERLOGIN ve todas
 * las cooperativas cliente; una cooperativa, solo la suya. Registrar, suspender, reactivar y dar de baja: solo
 * SERLOGIN (403 para una cooperativa). La cooperativa nace en central: aquí se registra su réplica con el id que
 * central le dio. No hay DELETE: una cooperativa no se borra, se da de baja.
 */
@RestController
@RequestMapping("/api/flota/cooperativa")
public class CooperativaController {

    private final ManageCooperativaUseCase useCase;
    private final ContextoResolver contextoResolver;

    public CooperativaController(ManageCooperativaUseCase useCase, ContextoResolver contextoResolver) {
        this.useCase = useCase;
        this.contextoResolver = contextoResolver;
    }

    @PostMapping
    public ResponseEntity<CooperativaResponse> register(@Valid @RequestBody CooperativaRequest request,
                                                        HttpServletRequest http) {
        Contexto contexto = contextoResolver.resolver(http);
        Cooperativa cooperativa = useCase.register(
                new RegisterCooperativaCommand(contexto, request.id(), request.slug(), request.nombre()));
        return ResponseEntity.created(URI.create("/api/flota/cooperativa/" + cooperativa.getOrgId()))
                .body(CooperativaResponse.fromDomain(cooperativa));
    }

    @GetMapping
    public List<CooperativaResponse> getAll(@RequestParam(defaultValue = "false") boolean incluirInactivas,
                                            HttpServletRequest http) {
        return useCase.list(contextoResolver.resolver(http), incluirInactivas)
                .stream()
                .map(CooperativaResponse::fromDomain)
                .toList();
    }

    @GetMapping("/{id}")
    public CooperativaResponse getById(@PathVariable Long id, HttpServletRequest http) {
        return CooperativaResponse.fromDomain(useCase.getById(contextoResolver.resolver(http), id));
    }

    @PostMapping("/{id}/suspender")
    public CooperativaResponse suspend(@PathVariable Long id, HttpServletRequest http) {
        return CooperativaResponse.fromDomain(useCase.suspend(contextoResolver.resolver(http), id));
    }

    @PostMapping("/{id}/reactivar")
    public CooperativaResponse reactivate(@PathVariable Long id, HttpServletRequest http) {
        return CooperativaResponse.fromDomain(useCase.reactivate(contextoResolver.resolver(http), id));
    }

    @PostMapping("/{id}/baja")
    public CooperativaResponse darDeBaja(@PathVariable Long id, HttpServletRequest http) {
        return CooperativaResponse.fromDomain(useCase.darDeBaja(contextoResolver.resolver(http), id));
    }
}

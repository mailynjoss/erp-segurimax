package com.serlogin.api.flota.cooperativa.infrastructure.web;

import com.serlogin.api.flota.cooperativa.application.in.ConsultCooperativaUseCase;
import com.serlogin.api.flota.cooperativa.infrastructure.web.dto.CooperativaResponse;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoResolver;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Solo lectura: las cooperativas las sincroniza SERLOGIN desde central. Quién consulta sale de la autenticación
 * (ContextoResolver): SERLOGIN ve todas las cooperativas cliente; una cooperativa, solo la suya. No hay POST,
 * PATCH ni DELETE.
 */
@RestController
@RequestMapping("/api/flota/cooperativa")
public class CooperativaController {

    private final ConsultCooperativaUseCase useCase;
    private final ContextoResolver contextoResolver;

    public CooperativaController(ConsultCooperativaUseCase useCase, ContextoResolver contextoResolver) {
        this.useCase = useCase;
        this.contextoResolver = contextoResolver;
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
}

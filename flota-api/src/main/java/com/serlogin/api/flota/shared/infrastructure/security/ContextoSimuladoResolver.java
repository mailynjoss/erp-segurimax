package com.serlogin.api.flota.shared.infrastructure.security;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.UnauthorizedException;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Component;

/**
 * SOLO PARA DESARROLLO. Los tokens de serlogin_central todavía no están definidos; mientras tanto el contexto
 * sale de cabeceras: X-Org-Id (obligatoria), X-Usuario-Id y X-Plataforma (opcionales). Se activa únicamente con
 * flota.seguridad.simulada=true (perfil "local"). Aun así, la base decide qué se ve: la seguridad por fila usa
 * app.org_id, y "plataforma" solo vale si esa organización es de tipo serlogin en registry.organizacion.
 */
@Component
@ConditionalOnProperty(name = "flota.seguridad.simulada", havingValue = "true")
public class ContextoSimuladoResolver implements ContextoResolver {

    @Override
    public Contexto resolver(HttpServletRequest request) {
        String org = request.getHeader("X-Org-Id");
        if (org == null || org.isBlank()) {
            throw new UnauthorizedException("Falta la cabecera X-Org-Id");
        }
        try {
            String usuario = request.getHeader("X-Usuario-Id");
            return new Contexto(
                    Long.parseLong(org.trim()),
                    "true".equalsIgnoreCase(request.getHeader("X-Plataforma")),
                    usuario == null || usuario.isBlank() ? null : Long.parseLong(usuario.trim()));
        } catch (IllegalArgumentException e) {
            throw new UnauthorizedException("Cabeceras de identificación inválidas");
        }
    }
}

package com.serlogin.api.flota.shared.infrastructure.security;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.UnauthorizedException;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Component;

/** Por defecto toda petición responde 401: hasta que exista la autenticación real, nadie entra por accidente. */
@Component
@ConditionalOnProperty(name = "flota.seguridad.simulada", havingValue = "false", matchIfMissing = true)
public class ContextoNoAutenticadoResolver implements ContextoResolver {

    @Override
    public Contexto resolver(HttpServletRequest request) {
        throw new UnauthorizedException("La autenticación no está configurada");
    }
}

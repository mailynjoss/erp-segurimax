package com.serlogin.api.acceso.infrastructure.web;

import com.serlogin.api.acceso.domain.UsuarioAutenticado;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.UnauthorizedException;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoResolver;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.context.annotation.Primary;
import org.springframework.stereotype.Component;

/**
 * El contexto (cooperativa, plataforma, usuario) sale del token de acceso ya validado por AutenticacionFilter.
 * Es @Primary: reemplaza al resolver de flota-api que responde 401 a todo (y al simulado por cabeceras).
 */
@Component
@Primary
public class ContextoTokenResolver implements ContextoResolver {

    @Override
    public Contexto resolver(HttpServletRequest request) {
        return contexto(request);
    }

    public static Contexto contexto(HttpServletRequest request) {
        UsuarioAutenticado u = usuario(request);
        return new Contexto(u.orgId(), u.plataforma(), u.usuarioId());
    }

    public static UsuarioAutenticado usuario(HttpServletRequest request) {
        Object u = request.getAttribute(AutenticacionFilter.ATRIBUTO);
        if (u instanceof UsuarioAutenticado usuario) {
            return usuario;
        }
        throw new UnauthorizedException("No autenticado");
    }
}

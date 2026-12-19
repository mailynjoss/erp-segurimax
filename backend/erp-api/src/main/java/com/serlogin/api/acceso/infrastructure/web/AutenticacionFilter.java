package com.serlogin.api.acceso.infrastructure.web;

import com.serlogin.api.acceso.application.AccesoService;
import com.serlogin.api.acceso.domain.UsuarioAutenticado;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.util.Optional;

/**
 * Toda petición a /api/** necesita "Authorization: Bearer &lt;token de acceso&gt;". Si el token es válido, quien
 * llama queda en el atributo {@link #ATRIBUTO} de la petición; si no, se responde 401 sin llegar al controlador.
 */
public class AutenticacionFilter extends OncePerRequestFilter {

    public static final String ATRIBUTO = UsuarioAutenticado.class.getName();

    private final AccesoService acceso;

    public AutenticacionFilter(AccesoService acceso) {
        this.acceso = acceso;
    }

    @Override
    protected boolean shouldNotFilter(HttpServletRequest request) {
        String ruta = request.getRequestURI().substring(request.getContextPath().length());
        return !ruta.startsWith("/api/") || "OPTIONS".equals(request.getMethod());
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws ServletException, IOException {
        String cabecera = request.getHeader("Authorization");
        Optional<UsuarioAutenticado> usuario = Optional.empty();
        if (cabecera != null && cabecera.regionMatches(true, 0, "Bearer ", 0, 7)) {
            usuario = acceso.validar(cabecera.substring(7).strip());
        }
        if (usuario.isEmpty()) {
            Respuestas.problema(response, 401, "No autenticado: falta un token de acceso válido",
                    "Bearer error=\"invalid_token\"");
            return;
        }
        request.setAttribute(ATRIBUTO, usuario.get());
        chain.doFilter(request, response);
    }
}

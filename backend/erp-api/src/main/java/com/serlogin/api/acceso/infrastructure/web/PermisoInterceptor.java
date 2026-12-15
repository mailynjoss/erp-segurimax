package com.serlogin.api.acceso.infrastructure.web;

import com.serlogin.api.acceso.domain.UsuarioAutenticado;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.web.servlet.HandlerInterceptor;

import java.util.Optional;

/** Antes de cada controlador de /api/**: exige el permiso que diga ReglasDePermiso para esa ruta y método. */
public class PermisoInterceptor implements HandlerInterceptor {

    private final ReglasDePermiso reglas;

    public PermisoInterceptor(ReglasDePermiso reglas) {
        this.reglas = reglas;
    }

    @Override
    public boolean preHandle(HttpServletRequest request, HttpServletResponse response, Object handler) throws Exception {
        String ruta = request.getRequestURI().substring(request.getContextPath().length());
        if (!ruta.startsWith("/api/") || "OPTIONS".equals(request.getMethod())) {
            return true;
        }
        Object atributo = request.getAttribute(AutenticacionFilter.ATRIBUTO);
        if (!(atributo instanceof UsuarioAutenticado usuario)) {
            Respuestas.problema(response, 401, "No autenticado", "Bearer");
            return false;
        }
        Optional<String> permiso = reglas.permisoPara(request.getMethod(), ruta);
        if (permiso.isEmpty()) {
            Respuestas.problema(response, 403, "Ruta sin permiso definido", null);
            return false;
        }
        if (!ReglasDePermiso.AUTENTICADO.equals(permiso.get()) && !usuario.tiene(permiso.get())) {
            Respuestas.problema(response, 403, "Su rol no tiene el permiso " + permiso.get(), null);
            return false;
        }
        return true;
    }
}

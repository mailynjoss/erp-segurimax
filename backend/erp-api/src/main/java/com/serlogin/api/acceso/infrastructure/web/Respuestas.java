package com.serlogin.api.acceso.infrastructure.web;

import jakarta.servlet.http.HttpServletResponse;

import java.io.IOException;

/** Respuestas de error escritas desde filtros e interceptores (fuera de los controladores), en formato ProblemDetail. */
final class Respuestas {

    private Respuestas() {
    }

    static void problema(HttpServletResponse response, int status, String detalle, String wwwAuthenticate)
            throws IOException {
        response.setStatus(status);
        if (wwwAuthenticate != null) {
            response.setHeader("WWW-Authenticate", wwwAuthenticate);
        }
        response.setContentType("application/problem+json");
        response.setCharacterEncoding("UTF-8");
        response.getWriter().write("{\"status\":" + status + ",\"detail\":\"" + detalle.replace("\"", "'") + "\"}");
    }
}

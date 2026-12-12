package com.serlogin.api.flota.shared.infrastructure.security;

import com.serlogin.api.flota.shared.application.Contexto;
import jakarta.servlet.http.HttpServletRequest;

/**
 * Saca de la petición quién llama y de qué cooperativa es. La cooperativa nunca sale del cuerpo ni de la
 * ruta de la petición, solo de la autenticación. Lanza UnauthorizedException si no se sabe quién es.
 */
public interface ContextoResolver {

    Contexto resolver(HttpServletRequest request);
}

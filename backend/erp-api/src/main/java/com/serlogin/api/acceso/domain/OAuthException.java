package com.serlogin.api.acceso.domain;

/**
 * Error del protocolo OAuth 2.0 (RFC 6749 §5.2): {@code error} es el código estándar (invalid_grant,
 * invalid_client, invalid_request…) y status el código HTTP. El mensaje no revela si una cuenta existe.
 */
public class OAuthException extends RuntimeException {

    private final String error;
    private final int status;

    public OAuthException(String error, String descripcion, int status) {
        super(descripcion);
        this.error = error;
        this.status = status;
    }

    public static OAuthException solicitudInvalida(String descripcion) {
        return new OAuthException("invalid_request", descripcion, 400);
    }

    public static OAuthException concesionInvalida(String descripcion) {
        return new OAuthException("invalid_grant", descripcion, 400);
    }

    public static OAuthException clienteInvalido() {
        return new OAuthException("invalid_client", "Cliente no reconocido o credenciales del cliente inválidas", 401);
    }

    public static OAuthException credencialesInvalidas() {
        // Mismo mensaje para correo inexistente, contraseña mala o cuenta bloqueada: no se revela cuál fue.
        return new OAuthException("invalid_credentials", "Correo o contraseña incorrectos", 401);
    }

    public String getError() {
        return error;
    }

    public int getStatus() {
        return status;
    }
}

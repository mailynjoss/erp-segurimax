package com.serlogin.api.acceso.application.out;

import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;

/**
 * Todo lo que el acceso necesita de serlogin_central. Las reglas (bloqueo por intentos, vida de códigos y sesiones,
 * rotación y robo de refresh tokens) las aplican las funciones app.* y oauth.* de la base; este puerto solo las llama.
 */
public interface IdentidadCentralPort {

    /** Una fila por organización donde la persona tiene cuenta activa (app.login_buscar). */
    List<CuentaLogin> buscarLogin(String email);

    void loginExitoso(long personaId);

    /** Cuenta el intento fallido; devuelve hasta cuándo queda bloqueada (o null). */
    Instant loginFallido(long personaId);

    boolean mfaActiva(long personaId);

    /** Crea oauth.sesion y registra el evento "login". */
    UUID crearSesion(long personaId, long usuarioId, long orgId, String ip, String userAgent, int horas);

    /** Persona dueña de una sesión vigente (no revocada ni vencida). */
    Optional<Long> personaDeSesion(UUID sesionId);

    /** La cuenta activa de la persona en esa organización. */
    Optional<Long> usuarioDePersonaEnOrg(long personaId, long orgId);

    Optional<ClienteOAuth> buscarCliente(String clientId);

    void guardarCodigo(long clienteId, long usuarioId, long orgId, String codigoHash, String redirectUri,
                       String[] scopes, String codeChallenge, UUID sesionId, Instant expira);

    CanjeCodigo canjearCodigo(long clienteId, String codigoHash, String redirectUri, String codeVerifier);

    void guardarRefresh(long clienteId, long usuarioId, long orgId, String valorHash, String[] scopes,
                        Instant expira, UUID sesionId);

    RotacionRefresh rotarRefresh(long clienteId, String valorHash, String nuevoHash, Instant expira);

    /** Lo que va dentro del token de acceso de esa cuenta. */
    DatosCuenta datosCuenta(long usuarioId, long orgId, String aplicacion);

    /** Para validar un token: la cuenta por su uuid público, si sigue activa. */
    Optional<CuentaPorUuid> cuentaPorUuid(UUID uuid, long orgId);

    /** Revoca la sesión (un trigger revoca sus refresh tokens) y registra "logout". */
    void cerrarSesion(UUID sesionId, long usuarioId, long orgId);

    void registrarEvento(String tipo, long usuarioId, long orgId, UUID sesionId, String ip, String userAgent, String descripcion);

    /** central.parametro_config globales (token_acceso_minutos, refresh_dias, sesion_horas, clave_largo_minimo…). */
    Map<String, String> parametros();

    List<String> historialClaves(long personaId, int cantidad);

    /** app.clave_cambiar: cierra todas las sesiones y refresh tokens de la persona. */
    void cambiarClave(long personaId, String hashNuevo, boolean forzarCambio);

    Optional<ClaveFirma> claveFirmaActiva();

    List<ClavePublica> clavesPublicas();

    void rotarClaveFirma(String kid, String algoritmo, String clavePublica, String clavePrivadaCifrada);

    record CuentaLogin(long usuarioId, long orgId, long personaId, String hashPassword, String estado,
                       boolean debeCambiar, Instant bloqueadaHasta) {
    }

    record ClienteOAuth(long clienteId, long appId, boolean confidencial, String secretHash, Set<String> grantTypes,
                        Set<String> scopes, String estado, Set<String> redirectUris) {
        public boolean activo() {
            return "activo".equals(estado);
        }
    }

    record CanjeCodigo(String resultado, Long usuarioId, Long orgId, String[] scopes, UUID sesionId) {
        public boolean ok() {
            return "ok".equals(resultado);
        }
    }

    record RotacionRefresh(String resultado, Long usuarioId, Long orgId, String[] scopes, UUID sesionId) {
        public boolean ok() {
            return "ok".equals(resultado);
        }
    }

    record DatosCuenta(long usuarioId, UUID uuid, long orgId, String orgSlug, String orgNombre, boolean plataforma,
                       String nombres, String email, Set<String> permisos) {
    }

    record CuentaPorUuid(long usuarioId, Instant tokensValidosDesde) {
    }

    record ClaveFirma(String kid, String algoritmo, String clavePrivadaCifrada) {
    }

    record ClavePublica(String kid, String algoritmo, String clavePublica, String estado) {
    }
}

package com.serlogin.api.acceso.application;

import com.serlogin.api.acceso.application.out.ContrasenaPort;
import com.serlogin.api.acceso.application.out.FirmaTokensPort;
import com.serlogin.api.acceso.application.out.FirmaTokensPort.TokenAcceso;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort.CanjeCodigo;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort.ClienteOAuth;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort.CuentaLogin;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort.CuentaPorUuid;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort.DatosCuenta;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort.RotacionRefresh;
import com.serlogin.api.acceso.application.out.ReplicaCentralPort;
import com.serlogin.api.acceso.application.out.ReplicaRegistryPort;
import com.serlogin.api.acceso.domain.Huellas;
import com.serlogin.api.acceso.domain.OAuthException;
import com.serlogin.api.acceso.domain.UsuarioAutenticado;

import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Proceso de sesión y tokens (ítems 1.1 y 1.2), según docs/central/AUTENTICACION_CENTRAL.md:
 * <ol>
 *   <li>login con correo y contraseña → sesión en oauth.sesion (cookie HttpOnly);</li>
 *   <li>/authorize con PKCE S256 → código de un solo uso (10 min como máximo; aquí 5);</li>
 *   <li>/token: canje del código o rotación del refresh token → token de acceso JWT ES256 + refresh nuevo;</li>
 *   <li>cada petición a la API presenta el token; se rechaza si se emitió antes de usuario.tokens_validos_desde.</li>
 * </ol>
 * Sin grant "password" ni "implicit". El segundo factor (TOTP) aún no está: una cuenta con MFA activo no entra
 * y recibe un error explícito, en vez de entrar sin él.
 */
public class AccesoService {

    private static final Duration VIDA_CODIGO = Duration.ofMinutes(5);
    // Huella argon2 de un valor al azar: con un correo inexistente se verifica contra ella para que la respuesta
    // tarde lo mismo que con uno real (no revelar qué correos existen).
    private final String huellaSenuelo;

    private final IdentidadCentralPort central;
    private final ContrasenaPort contrasenas;
    private final FirmaTokensPort firma;
    private final ReplicaCentralPort replicaCentral;
    private final ReplicaRegistryPort replicaRegistry;
    private final String aplicacion;
    private final Clock reloj;

    private final Map<String, Cache<CuentaPorUuid>> cuentas = new ConcurrentHashMap<>();
    private volatile Cache<Map<String, String>> parametros;

    public AccesoService(IdentidadCentralPort central, ContrasenaPort contrasenas, FirmaTokensPort firma,
                         ReplicaCentralPort replicaCentral, ReplicaRegistryPort replicaRegistry,
                         String aplicacion, Clock reloj) {
        this.central = central;
        this.contrasenas = contrasenas;
        this.firma = firma;
        this.replicaCentral = replicaCentral;
        this.replicaRegistry = replicaRegistry;
        this.aplicacion = aplicacion;
        this.reloj = reloj;
        this.huellaSenuelo = contrasenas.huella(Huellas.nuevoSecreto());
    }

    // ── 1. Login ─────────────────────────────────────────────────────────

    /** Organizaciones donde la persona puede entrar; el cliente elige una al pedir /authorize. */
    public record ResultadoLogin(UUID sesionId, List<Long> organizaciones, int horas) {
    }

    public ResultadoLogin login(String email, String clave, String ip, String userAgent) {
        CuentaLogin cuenta = verificarCredenciales(email, clave, ip, userAgent);
        if (central.mfaActiva(cuenta.personaId())) {
            throw new OAuthException("mfa_no_disponible",
                    "Esta cuenta tiene segundo factor; el ingreso con segundo factor aún no está habilitado", 403);
        }
        if (cuenta.debeCambiar()) {
            throw new OAuthException("cambio_de_clave_requerido",
                    "Debe cambiar su contraseña antes de entrar (POST /oauth/clave)", 403);
        }
        int horas = entero("sesion_horas", 12);
        UUID sesion = central.crearSesion(cuenta.personaId(), cuenta.usuarioId(), cuenta.orgId(), ip, userAgent, horas);
        List<Long> orgs = central.buscarLogin(email).stream().map(CuentaLogin::orgId).distinct().sorted().toList();
        return new ResultadoLogin(sesion, orgs, horas);
    }

    /**
     * Cambia la contraseña conociendo la actual (también la inicial marcada "debe cambiar"). La nueva cumple el largo
     * mínimo y no repite ninguna de las últimas. Cambiarla cierra todas las sesiones de la persona.
     */
    public void cambiarClave(String email, String actual, String nueva, String ip, String userAgent) {
        CuentaLogin cuenta = verificarCredenciales(email, actual, ip, userAgent);
        int minimo = entero("clave_largo_minimo", 10);
        if (nueva == null || nueva.length() < minimo) {
            throw OAuthException.solicitudInvalida("La contraseña nueva debe tener al menos " + minimo + " caracteres");
        }
        if (nueva.equals(actual)) {
            throw OAuthException.solicitudInvalida("La contraseña nueva debe ser distinta de la actual");
        }
        for (String anterior : central.historialClaves(cuenta.personaId(), entero("clave_historial", 5))) {
            if (contrasenas.coincide(nueva, anterior)) {
                throw OAuthException.solicitudInvalida("La contraseña nueva no puede repetir una de las últimas usadas");
            }
        }
        central.cambiarClave(cuenta.personaId(), contrasenas.huella(nueva), false);
        central.registrarEvento("cambio_clave", cuenta.usuarioId(), cuenta.orgId(), null, ip, userAgent, null);
    }

    private CuentaLogin verificarCredenciales(String email, String clave, String ip, String userAgent) {
        if (email == null || email.isBlank() || clave == null || clave.isEmpty()) {
            throw OAuthException.credencialesInvalidas();
        }
        List<CuentaLogin> filas = central.buscarLogin(email.strip());
        if (filas.isEmpty()) {
            contrasenas.coincide(clave, huellaSenuelo);
            throw OAuthException.credencialesInvalidas();
        }
        CuentaLogin cuenta = filas.get(0);
        if (cuenta.bloqueadaHasta() != null && cuenta.bloqueadaHasta().isAfter(reloj.instant())) {
            contrasenas.coincide(clave, huellaSenuelo);
            throw OAuthException.credencialesInvalidas();
        }
        if (cuenta.hashPassword() == null || !contrasenas.coincide(clave, cuenta.hashPassword())) {
            central.loginFallido(cuenta.personaId());
            central.registrarEvento("login_fallido", cuenta.usuarioId(), cuenta.orgId(), null, ip, userAgent, null);
            throw OAuthException.credencialesInvalidas();
        }
        central.loginExitoso(cuenta.personaId());
        return cuenta;
    }

    // ── 2. Autorizar ─────────────────────────────────────────────────────

    public record SolicitudAutorizacion(String responseType, String clientId, String redirectUri, String scope,
                                        String state, String codeChallenge, String codeChallengeMethod, Long org) {
    }

    /** Resultado: o hay que mandar al login (sin sesión), o se vuelve a la redirect_uri con el código. */
    public sealed interface ResultadoAutorizacion permits IrAlLogin, VolverConCodigo {
    }

    public record IrAlLogin() implements ResultadoAutorizacion {
    }

    public record VolverConCodigo(String redirectUri, String code, String state) implements ResultadoAutorizacion {
    }

    public ResultadoAutorizacion autorizar(SolicitudAutorizacion s, UUID sesionId) {
        // Lo que no permite volver a la redirect_uri con seguridad se responde aquí mismo (nunca se redirige a una
        // URI que no esté registrada, ni siquiera para informar el error).
        ClienteOAuth cliente = central.buscarCliente(s.clientId())
                .filter(ClienteOAuth::activo)
                .orElseThrow(OAuthException::clienteInvalido);
        if (s.redirectUri() == null || !cliente.redirectUris().contains(s.redirectUri())) {
            throw OAuthException.solicitudInvalida("redirect_uri no registrada para este cliente");
        }
        if (!cliente.grantTypes().contains("authorization_code")) {
            throw new OAuthException("unauthorized_client", "El cliente no usa el flujo de código", 400);
        }
        if (!"code".equals(s.responseType())) {
            throw new OAuthException("unsupported_response_type", "Solo response_type=code", 400);
        }
        if (!"S256".equals(s.codeChallengeMethod()) || !Huellas.challengeValido(s.codeChallenge())) {
            throw OAuthException.solicitudInvalida("Falta code_challenge con code_challenge_method=S256 (PKCE)");
        }
        String[] scopes = scopesPermitidos(s.scope(), cliente);

        Optional<Long> persona = sesionId == null ? Optional.empty() : central.personaDeSesion(sesionId);
        if (persona.isEmpty()) {
            return new IrAlLogin();
        }
        if (s.org() == null) {
            throw OAuthException.solicitudInvalida("Indique la organización con el parámetro org");
        }
        long usuarioId = central.usuarioDePersonaEnOrg(persona.get(), s.org())
                .orElseThrow(() -> new OAuthException("access_denied", "No tiene una cuenta activa en esa organización", 403));

        String code = Huellas.nuevoSecreto();
        central.guardarCodigo(cliente.clienteId(), usuarioId, s.org(), Huellas.sha256(code), s.redirectUri(), scopes,
                s.codeChallenge(), sesionId, reloj.instant().plus(VIDA_CODIGO));
        return new VolverConCodigo(s.redirectUri(), code, s.state());
    }

    private static String[] scopesPermitidos(String scope, ClienteOAuth cliente) {
        if (scope == null || scope.isBlank()) {
            return new String[0];
        }
        Set<String> pedidos = new HashSet<>(Arrays.asList(scope.strip().split("\\s+")));
        if (!cliente.scopes().containsAll(pedidos)) {
            throw new OAuthException("invalid_scope", "El cliente no tiene alguno de los scopes pedidos", 400);
        }
        return pedidos.stream().sorted().toArray(String[]::new);
    }

    // ── 3. Token ─────────────────────────────────────────────────────────

    public record SolicitudToken(String grantType, String clientId, String clientSecret, String code,
                                 String redirectUri, String codeVerifier, String refreshToken) {
    }

    public record RespuestaToken(String accessToken, String tokenType, long expiresIn, String refreshToken,
                                 String scope) {
    }

    public RespuestaToken token(SolicitudToken s, String ip, String userAgent) {
        ClienteOAuth cliente = autenticarCliente(s.clientId(), s.clientSecret());
        if (s.grantType() == null || !cliente.grantTypes().contains(s.grantType())) {
            throw new OAuthException("unsupported_grant_type", "grant_type no permitido para este cliente", 400);
        }
        return switch (s.grantType()) {
            case "authorization_code" -> canjearCodigo(cliente, s);
            case "refresh_token" -> renovar(cliente, s, ip, userAgent);
            default -> throw new OAuthException("unsupported_grant_type", "grant_type no soportado", 400);
        };
    }

    private RespuestaToken canjearCodigo(ClienteOAuth cliente, SolicitudToken s) {
        if (s.code() == null || s.redirectUri() == null || !Huellas.verifierValido(s.codeVerifier())) {
            throw OAuthException.solicitudInvalida("Faltan code, redirect_uri o code_verifier válidos");
        }
        CanjeCodigo canje = central.canjearCodigo(cliente.clienteId(), Huellas.sha256(s.code()), s.redirectUri(),
                s.codeVerifier());
        if (!canje.ok()) {
            throw OAuthException.concesionInvalida("Código rechazado: " + canje.resultado());
        }
        String refresh = Huellas.nuevoSecreto();
        central.guardarRefresh(cliente.clienteId(), canje.usuarioId(), canje.orgId(), Huellas.sha256(refresh),
                canje.scopes(), venceRefresh(), canje.sesionId());
        return emitir(canje.usuarioId(), canje.orgId(), canje.sesionId(), canje.scopes(), refresh);
    }

    private RespuestaToken renovar(ClienteOAuth cliente, SolicitudToken s, String ip, String userAgent) {
        if (s.refreshToken() == null || s.refreshToken().isBlank()) {
            throw OAuthException.solicitudInvalida("Falta refresh_token");
        }
        String nuevo = Huellas.nuevoSecreto();
        RotacionRefresh r = central.rotarRefresh(cliente.clienteId(), Huellas.sha256(s.refreshToken()),
                Huellas.sha256(nuevo), venceRefresh());
        if (!r.ok()) {
            if ("reutilizado".equals(r.resultado()) && r.usuarioId() != null) {
                // La base ya revocó toda la familia: alguien repitió un refresh token usado.
                central.registrarEvento("otro", r.usuarioId(), 0, null, ip, userAgent,
                        "Refresh token reutilizado: se revocó toda su familia");
            }
            throw OAuthException.concesionInvalida("Refresh token rechazado: " + r.resultado());
        }
        central.registrarEvento("renovacion", r.usuarioId(), r.orgId(), r.sesionId(), ip, userAgent, null);
        return emitir(r.usuarioId(), r.orgId(), r.sesionId(), r.scopes(), nuevo);
    }

    private RespuestaToken emitir(long usuarioId, long orgId, UUID sesionId, String[] scopes, String refresh) {
        DatosCuenta cuenta = central.datosCuenta(usuarioId, orgId, aplicacion);
        // 1.7: el ERP reconoce a la organización y al usuario antes de que use el token.
        replicaRegistry.replicar(replicaCentral.organizacion(orgId), replicaCentral.usuario(usuarioId));

        Instant ahora = reloj.instant().truncatedTo(ChronoUnit.SECONDS);
        long minutos = Math.min(15, Math.max(5, entero("token_acceso_minutos", 10)));
        Instant expira = ahora.plus(Duration.ofMinutes(minutos));
        String jwt = firma.firmar(new TokenAcceso(cuenta.uuid(), orgId, cuenta.plataforma(), sesionId,
                cuenta.permisos().stream().sorted().toList(), UUID.randomUUID().toString(), ahora, expira));
        String scope = scopes == null ? "" : String.join(" ", scopes);
        return new RespuestaToken(jwt, "Bearer", minutos * 60, refresh, scope);
    }

    private Instant venceRefresh() {
        return reloj.instant().plus(Duration.ofDays(Math.min(90, Math.max(1, entero("refresh_dias", 30)))));
    }

    private ClienteOAuth autenticarCliente(String clientId, String clientSecret) {
        ClienteOAuth cliente = central.buscarCliente(clientId).filter(ClienteOAuth::activo)
                .orElseThrow(OAuthException::clienteInvalido);
        if (cliente.confidencial()) {
            if (clientSecret == null || cliente.secretHash() == null
                    || !contrasenas.coincide(clientSecret, cliente.secretHash())) {
                throw OAuthException.clienteInvalido();
            }
        }
        return cliente;
    }

    // ── 4. Validar un token en cada petición ────────────────────────────

    public Optional<UsuarioAutenticado> validar(String jwt) {
        Optional<TokenAcceso> token = firma.verificar(jwt);
        if (token.isEmpty()) {
            return Optional.empty();
        }
        TokenAcceso t = token.get();
        Optional<CuentaPorUuid> cuenta = cuentaVigente(t.sujeto(), t.orgId());
        if (cuenta.isEmpty() || t.emitido().isBefore(cuenta.get().tokensValidosDesde().truncatedTo(ChronoUnit.SECONDS))) {
            return Optional.empty();
        }
        return Optional.of(new UsuarioAutenticado(cuenta.get().usuarioId(), t.sujeto(), t.orgId(), t.plataforma(),
                Set.copyOf(t.permisos()), t.sesionId()));
    }

    private Optional<CuentaPorUuid> cuentaVigente(UUID uuid, long orgId) {
        String clave = uuid + "@" + orgId;
        Cache<CuentaPorUuid> c = cuentas.get(clave);
        if (c != null && c.vigente(reloj.instant())) {
            return Optional.of(c.valor());
        }
        Optional<CuentaPorUuid> leida = central.cuentaPorUuid(uuid, orgId);
        leida.ifPresentOrElse(
                v -> cuentas.put(clave, new Cache<>(v, reloj.instant().plusSeconds(segundosCache()))),
                () -> cuentas.remove(clave));
        return leida;
    }

    // ── 5. Datos de quien llama y cierre de sesión ──────────────────────

    public DatosCuenta yo(UsuarioAutenticado u) {
        return central.datosCuenta(u.usuarioId(), u.orgId(), aplicacion);
    }

    public void cerrarSesion(UsuarioAutenticado u) {
        if (u.sesionId() != null) {
            central.cerrarSesion(u.sesionId(), u.usuarioId(), u.orgId());
        }
        cuentas.remove(u.uuid() + "@" + u.orgId());
    }

    // ── Parámetros de central ───────────────────────────────────────────

    private int entero(String clave, int porDefecto) {
        String valor = parametrosVigentes().get(clave);
        try {
            return valor == null ? porDefecto : Integer.parseInt(valor.strip());
        } catch (NumberFormatException e) {
            return porDefecto;
        }
    }

    private Map<String, String> parametrosVigentes() {
        Cache<Map<String, String>> p = parametros;
        if (p == null || !p.vigente(reloj.instant())) {
            p = new Cache<>(central.parametros(), reloj.instant().plusSeconds(60));
            parametros = p;
        }
        return p.valor();
    }

    private long segundosCache() {
        String valor = parametrosVigentes().get("cache_permisos_segundos");
        try {
            return valor == null ? 60 : Math.max(0, Math.min(300, Long.parseLong(valor.strip())));
        } catch (NumberFormatException e) {
            return 60;
        }
    }

    private record Cache<T>(T valor, Instant vence) {
        boolean vigente(Instant ahora) {
            return ahora.isBefore(vence);
        }
    }
}

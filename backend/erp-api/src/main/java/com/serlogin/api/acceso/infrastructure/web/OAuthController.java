package com.serlogin.api.acceso.infrastructure.web;

import com.serlogin.api.acceso.application.AccesoService;
import com.serlogin.api.acceso.application.AccesoService.IrAlLogin;
import com.serlogin.api.acceso.application.AccesoService.ResultadoAutorizacion;
import com.serlogin.api.acceso.application.AccesoService.ResultadoLogin;
import com.serlogin.api.acceso.application.AccesoService.RespuestaToken;
import com.serlogin.api.acceso.application.AccesoService.SolicitudAutorizacion;
import com.serlogin.api.acceso.application.AccesoService.SolicitudToken;
import com.serlogin.api.acceso.application.AccesoService.VolverConCodigo;
import com.serlogin.api.acceso.application.out.FirmaTokensPort;
import com.serlogin.api.acceso.domain.OAuthException;
import com.serlogin.api.acceso.domain.UsuarioAutenticado;
import jakarta.servlet.http.Cookie;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseCookie;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.util.UriComponentsBuilder;

import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * Puntos de entrada estándar de OAuth 2.0 / OIDC sobre serlogin_central: así la web y la app móvil dependen del
 * protocolo y no de esta implementación.
 */
@RestController
public class OAuthController {

    static final String COOKIE_SESION = "serlogin_sesion";

    private final AccesoService acceso;
    private final FirmaTokensPort firma;
    private final String urlLogin;
    private final boolean cookieSegura;
    private final String emisor;

    public OAuthController(AccesoService acceso, FirmaTokensPort firma,
                           @Value("${acceso.url-login}") String urlLogin,
                           @Value("${acceso.cookie-segura:true}") boolean cookieSegura,
                           @Value("${acceso.emisor}") String emisor) {
        this.acceso = acceso;
        this.firma = firma;
        this.urlLogin = urlLogin;
        this.cookieSegura = cookieSegura;
        this.emisor = emisor;
    }

    public record LoginRequest(String email, String clave) {
    }

    public record LoginResponse(List<Long> organizaciones) {
    }

    /** Formulario de login: crea la sesión de CENTRAL en una cookie HttpOnly. No entrega tokens. */
    @PostMapping(path = "/oauth/login", consumes = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<LoginResponse> login(@RequestBody LoginRequest body, HttpServletRequest request) {
        ResultadoLogin r = acceso.login(body.email(), body.clave(), ip(request), request.getHeader("User-Agent"));
        ResponseCookie cookie = ResponseCookie.from(COOKIE_SESION, r.sesionId().toString())
                .httpOnly(true).secure(cookieSegura).sameSite("Lax").path("/oauth")
                .maxAge(Duration.ofHours(r.horas())).build();
        return ResponseEntity.ok().header(HttpHeaders.SET_COOKIE, cookie.toString())
                .cacheControl(CacheControl.noStore()).body(new LoginResponse(r.organizaciones()));
    }

    public record CambioClaveRequest(String email, String actual, String nueva) {
    }

    @PostMapping(path = "/oauth/clave", consumes = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<Void> cambiarClave(@RequestBody CambioClaveRequest body, HttpServletRequest request) {
        acceso.cambiarClave(body.email(), body.actual(), body.nueva(), ip(request), request.getHeader("User-Agent"));
        return ResponseEntity.noContent().build();
    }

    @GetMapping("/oauth/authorize")
    public ResponseEntity<Void> authorize(@RequestParam(name = "response_type", required = false) String responseType,
                                          @RequestParam(name = "client_id", required = false) String clientId,
                                          @RequestParam(name = "redirect_uri", required = false) String redirectUri,
                                          @RequestParam(name = "scope", required = false) String scope,
                                          @RequestParam(name = "state", required = false) String state,
                                          @RequestParam(name = "code_challenge", required = false) String challenge,
                                          @RequestParam(name = "code_challenge_method", required = false) String metodo,
                                          @RequestParam(name = "org", required = false) Long org,
                                          HttpServletRequest request) {
        ResultadoAutorizacion r = acceso.autorizar(
                new SolicitudAutorizacion(responseType, clientId, redirectUri, scope, state, challenge, metodo, org),
                sesion(request));
        String destino;
        if (r instanceof IrAlLogin) {
            String volver = request.getRequestURL() + (request.getQueryString() == null ? "" : "?" + request.getQueryString());
            destino = UriComponentsBuilder.fromUriString(urlLogin).queryParam("volver", "{v}").encode()
                    .buildAndExpand(volver).toUriString();
        } else {
            VolverConCodigo v = (VolverConCodigo) r;
            UriComponentsBuilder b = UriComponentsBuilder.fromUriString(v.redirectUri()).queryParam("code", "{c}");
            if (v.state() != null) {
                b.queryParam("state", "{s}");
            }
            destino = b.encode().buildAndExpand(v.state() == null ? new Object[]{v.code()} : new Object[]{v.code(), v.state()})
                    .toUriString();
        }
        return ResponseEntity.status(HttpStatus.FOUND).header(HttpHeaders.LOCATION, destino)
                .cacheControl(CacheControl.noStore()).build();
    }

    @PostMapping(path = "/oauth/token", consumes = MediaType.APPLICATION_FORM_URLENCODED_VALUE)
    public ResponseEntity<Map<String, Object>> token(@RequestParam Map<String, String> form, HttpServletRequest request) {
        String clientId = form.get("client_id");
        String secret = form.get("client_secret");
        String basic = request.getHeader(HttpHeaders.AUTHORIZATION);
        if (basic != null && basic.regionMatches(true, 0, "Basic ", 0, 6)) {
            String[] partes = new String(Base64.getDecoder().decode(basic.substring(6).strip()), StandardCharsets.UTF_8)
                    .split(":", 2);
            clientId = java.net.URLDecoder.decode(partes[0], StandardCharsets.UTF_8);
            secret = partes.length > 1 ? java.net.URLDecoder.decode(partes[1], StandardCharsets.UTF_8) : null;
        }
        RespuestaToken t = acceso.token(new SolicitudToken(form.get("grant_type"), clientId, secret, form.get("code"),
                form.get("redirect_uri"), form.get("code_verifier"), form.get("refresh_token")),
                ip(request), request.getHeader("User-Agent"));
        Map<String, Object> cuerpo = new LinkedHashMap<>();
        cuerpo.put("access_token", t.accessToken());
        cuerpo.put("token_type", t.tokenType());
        cuerpo.put("expires_in", t.expiresIn());
        cuerpo.put("refresh_token", t.refreshToken());
        if (!t.scope().isEmpty()) {
            cuerpo.put("scope", t.scope());
        }
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).header("Pragma", "no-cache").body(cuerpo);
    }

    /** Cierra la sesión del token (y con ella sus refresh tokens) y borra la cookie. */
    @PostMapping("/api/logout")
    public ResponseEntity<Void> logout(HttpServletRequest request) {
        UsuarioAutenticado u = ContextoTokenResolver.usuario(request);
        acceso.cerrarSesion(u);
        ResponseCookie borrar = ResponseCookie.from(COOKIE_SESION, "").httpOnly(true).secure(cookieSegura)
                .sameSite("Lax").path("/oauth").maxAge(0).build();
        return ResponseEntity.noContent().header(HttpHeaders.SET_COOKIE, borrar.toString()).build();
    }

    @GetMapping("/.well-known/jwks.json")
    public ResponseEntity<Map<String, Object>> jwks() {
        return ResponseEntity.ok().cacheControl(CacheControl.maxAge(Duration.ofMinutes(5))).body(firma.jwks());
    }

    @GetMapping("/.well-known/openid-configuration")
    public Map<String, Object> descubrimiento() {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("issuer", emisor);
        m.put("authorization_endpoint", emisor + "/oauth/authorize");
        m.put("token_endpoint", emisor + "/oauth/token");
        m.put("jwks_uri", emisor + "/.well-known/jwks.json");
        m.put("response_types_supported", List.of("code"));
        m.put("grant_types_supported", List.of("authorization_code", "refresh_token"));
        m.put("code_challenge_methods_supported", List.of("S256"));
        m.put("token_endpoint_auth_methods_supported", List.of("client_secret_basic", "client_secret_post", "none"));
        m.put("id_token_signing_alg_values_supported", List.of("ES256"));
        return m;
    }

    @ExceptionHandler(OAuthException.class)
    public ResponseEntity<Map<String, Object>> oauthError(OAuthException e) {
        Map<String, Object> cuerpo = new LinkedHashMap<>();
        cuerpo.put("error", e.getError());
        cuerpo.put("error_description", e.getMessage());
        return ResponseEntity.status(e.getStatus()).cacheControl(CacheControl.noStore()).body(cuerpo);
    }

    private static UUID sesion(HttpServletRequest request) {
        if (request.getCookies() == null) {
            return null;
        }
        for (Cookie c : request.getCookies()) {
            if (COOKIE_SESION.equals(c.getName())) {
                try {
                    return UUID.fromString(c.getValue());
                } catch (IllegalArgumentException e) {
                    return null;
                }
            }
        }
        return null;
    }

    // Detrás de Caddy la IP real viene en X-Forwarded-For (server.forward-headers-strategy la confía solo si se configura).
    private static String ip(HttpServletRequest request) {
        return request.getRemoteAddr();
    }
}

package com.serlogin.api.acceso.application;

import com.serlogin.api.acceso.application.AccesoService.IrAlLogin;
import com.serlogin.api.acceso.application.AccesoService.SolicitudAutorizacion;
import com.serlogin.api.acceso.application.AccesoService.SolicitudToken;
import com.serlogin.api.acceso.application.AccesoService.VolverConCodigo;
import com.serlogin.api.acceso.application.out.ContrasenaPort;
import com.serlogin.api.acceso.application.out.FirmaTokensPort;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort;
import com.serlogin.api.acceso.application.out.ReplicaCentralPort;
import com.serlogin.api.acceso.application.out.ReplicaRegistryPort;
import com.serlogin.api.acceso.domain.OAuthException;
import com.serlogin.api.acceso.domain.UsuarioAutenticado;
import org.junit.jupiter.api.Test;

import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class AccesoServiceTest {

    private static final Instant AHORA = Instant.parse("2026-12-15T12:00:00Z");
    private static final UUID UUID_USUARIO = UUID.fromString("00000000-0000-0000-0000-000000000005");
    private static final UUID SESION = UUID.fromString("00000000-0000-0000-0000-00000000000a");
    private static final String CHALLENGE = "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM";

    /** Central en memoria: una persona (id 9) con cuenta 5 en la organización 2. */
    static class CentralFalso implements IdentidadCentralPort {
        Instant bloqueadaHasta;
        boolean debeCambiar;
        int fallidos;
        Instant tokensValidosDesde = AHORA.minusSeconds(3600);
        final List<String> eventos = new ArrayList<>();
        String codigoGuardado;
        String canje = "ok";

        @Override public List<CuentaLogin> buscarLogin(String email) {
            return email.equals("ana@x.test") ? List.of(new CuentaLogin(5, 2, 9, "ok:clave-buena", "activo", debeCambiar, bloqueadaHasta)) : List.of();
        }
        @Override public void loginExitoso(long p) { }
        @Override public Instant loginFallido(long p) { fallidos++; return null; }
        @Override public boolean mfaActiva(long p) { return false; }
        @Override public UUID crearSesion(long p, long u, long o, String ip, String ua, int h) { return SESION; }
        @Override public Optional<Long> personaDeSesion(UUID s) { return SESION.equals(s) ? Optional.of(9L) : Optional.empty(); }
        @Override public Optional<Long> usuarioDePersonaEnOrg(long p, long o) { return o == 2 ? Optional.of(5L) : Optional.empty(); }
        @Override public Optional<ClienteOAuth> buscarCliente(String id) {
            return "web".equals(id) ? Optional.of(new ClienteOAuth(1, 1, false, null, Set.of("authorization_code", "refresh_token"),
                    Set.of(), "activo", Set.of("https://app.test/cb"))) : Optional.empty();
        }
        @Override public void guardarCodigo(long c, long u, long o, String h, String r, String[] s, String ch, UUID se, Instant e) { codigoGuardado = h; }
        @Override public CanjeCodigo canjearCodigo(long c, String h, String r, String v) {
            return "ok".equals(canje) ? new CanjeCodigo("ok", 5L, 2L, new String[0], SESION) : new CanjeCodigo(canje, null, null, null, null);
        }
        @Override public void guardarRefresh(long c, long u, long o, String h, String[] s, Instant e, UUID se) { }
        @Override public RotacionRefresh rotarRefresh(long c, String h, String n, Instant e) { return new RotacionRefresh("reutilizado", 5L, null, null, null); }
        @Override public DatosCuenta datosCuenta(long u, long o, String app) {
            return new DatosCuenta(u, UUID_USUARIO, o, "coop", "Coop", false, "Ana", "ana@x.test", Set.of("flota.vehiculos:leer"));
        }
        @Override public Optional<CuentaPorUuid> cuentaPorUuid(UUID uuid, long o) { return Optional.of(new CuentaPorUuid(5, tokensValidosDesde)); }
        @Override public void cerrarSesion(UUID s, long u, long o) { }
        @Override public void registrarEvento(String t, long u, long o, UUID s, String ip, String ua, String d) { eventos.add(t); }
        @Override public Map<String, String> parametros() { return Map.of("token_acceso_minutos", "10"); }
        @Override public List<String> historialClaves(long p, int n) { return List.of("ok:anterior-1234"); }
        @Override public void cambiarClave(long p, String h, boolean f) { }
        @Override public Optional<ClaveFirma> claveFirmaActiva() { return Optional.empty(); }
        @Override public List<ClavePublica> clavesPublicas() { return List.of(); }
        @Override public void rotarClaveFirma(String k, String a, String p, String c) { }
    }

    /** "Huella" de prueba: ok:&lt;clave&gt;. */
    static class ContrasenasFalsas implements ContrasenaPort {
        @Override public boolean coincide(String clave, String huella) { return huella != null && huella.equals("ok:" + clave); }
        @Override public boolean convieneRehacer(String huella) { return false; }
        @Override public String huella(String clave) { return "ok:" + clave; }
    }

    /** El JWT de prueba es el propio objeto guardado en un mapa. */
    static class FirmaFalsa implements FirmaTokensPort {
        final Map<String, TokenAcceso> emitidos = new java.util.HashMap<>();
        @Override public String firmar(TokenAcceso t) { emitidos.put(t.jti(), t); return t.jti(); }
        @Override public Optional<TokenAcceso> verificar(String jwt) { return Optional.ofNullable(emitidos.get(jwt)); }
        @Override public Map<String, Object> jwks() { return Map.of(); }
    }

    private final CentralFalso central = new CentralFalso();
    private final FirmaFalsa firma = new FirmaFalsa();
    private final List<Long> replicados = new ArrayList<>();
    private final AccesoService service = new AccesoService(central, new ContrasenasFalsas(), firma,
            new ReplicaCentralPort() {
                @Override public ReplicaRegistryPort.OrganizacionReplica organizacion(long o) {
                    return new ReplicaRegistryPort.OrganizacionReplica(o, "coop", "Coop", "cliente", "activa");
                }
                @Override public ReplicaRegistryPort.UsuarioReplica usuario(long u) {
                    return new ReplicaRegistryPort.UsuarioReplica(u, 2, "Ana", "ana@x.test", "activo");
                }
            },
            (o, u) -> replicados.add(u.usuarioId()),
            "serlogin-erp", Clock.fixed(AHORA, ZoneOffset.UTC));

    @Test
    void login_correcto_crea_sesion_y_lista_organizaciones() {
        AccesoService.ResultadoLogin r = service.login("ana@x.test", "clave-buena", "127.0.0.1", "test");
        assertEquals(SESION, r.sesionId());
        assertEquals(List.of(2L), r.organizaciones());
    }

    @Test
    void clave_mala_cuenta_el_intento_y_no_revela_nada() {
        OAuthException e = assertThrows(OAuthException.class, () -> service.login("ana@x.test", "mala", null, null));
        OAuthException inexistente = assertThrows(OAuthException.class, () -> service.login("nadie@x.test", "mala", null, null));
        assertEquals(e.getMessage(), inexistente.getMessage());
        assertEquals(1, central.fallidos);
        assertTrue(central.eventos.contains("login_fallido"));
    }

    @Test
    void cuenta_bloqueada_responde_igual_que_clave_mala_aunque_la_clave_sea_buena() {
        central.bloqueadaHasta = AHORA.plusSeconds(600);
        OAuthException e = assertThrows(OAuthException.class, () -> service.login("ana@x.test", "clave-buena", null, null));
        assertEquals("invalid_credentials", e.getError());
    }

    @Test
    void contrasena_que_debe_cambiarse_no_entra() {
        central.debeCambiar = true;
        assertEquals("cambio_de_clave_requerido",
                assertThrows(OAuthException.class, () -> service.login("ana@x.test", "clave-buena", null, null)).getError());
    }

    @Test
    void la_clave_nueva_no_repite_una_anterior_ni_es_corta() {
        assertThrows(OAuthException.class, () -> service.cambiarClave("ana@x.test", "clave-buena", "anterior-1234", null, null));
        assertThrows(OAuthException.class, () -> service.cambiarClave("ana@x.test", "clave-buena", "corta", null, null));
        service.cambiarClave("ana@x.test", "clave-buena", "una-clave-nueva-larga", null, null);
        assertTrue(central.eventos.contains("cambio_clave"));
    }

    @Test
    void authorize_sin_sesion_manda_al_login_y_con_sesion_entrega_codigo() {
        SolicitudAutorizacion s = new SolicitudAutorizacion("code", "web", "https://app.test/cb", null, "st", CHALLENGE, "S256", 2L);
        assertInstanceOf(IrAlLogin.class, service.autorizar(s, null));
        VolverConCodigo v = assertInstanceOf(VolverConCodigo.class, service.autorizar(s, SESION));
        assertEquals("st", v.state());
        assertEquals(com.serlogin.api.acceso.domain.Huellas.sha256(v.code()), central.codigoGuardado);
    }

    @Test
    void authorize_rechaza_redirect_no_registrada_sin_pkce_o_en_otra_organizacion() {
        assertThrows(OAuthException.class, () -> service.autorizar(new SolicitudAutorizacion("code", "web",
                "https://malo.test/cb", null, null, CHALLENGE, "S256", 2L), SESION));
        assertThrows(OAuthException.class, () -> service.autorizar(new SolicitudAutorizacion("code", "web",
                "https://app.test/cb", null, null, CHALLENGE, "plain", 2L), SESION));
        assertEquals("access_denied", assertThrows(OAuthException.class, () -> service.autorizar(new SolicitudAutorizacion(
                "code", "web", "https://app.test/cb", null, null, CHALLENGE, "S256", 3L), SESION)).getError());
    }

    @Test
    void el_canje_emite_un_token_valido_y_replica_al_usuario() {
        AccesoService.RespuestaToken t = service.token(new SolicitudToken("authorization_code", "web", null, "codigo",
                "https://app.test/cb", "dBjftJeZ4CVP-1B0FVy-q6rgLKPN7qsuqMPGdV-2OF8", null), null, null);
        assertEquals(600, t.expiresIn());
        assertEquals(List.of(5L), replicados);
        UsuarioAutenticado u = service.validar(t.accessToken()).orElseThrow();
        assertEquals(5, u.usuarioId());
        assertEquals(2, u.orgId());
        assertTrue(u.tiene("flota.vehiculos:leer"));
    }

    @Test
    void un_codigo_usado_o_vencido_no_da_token() {
        central.canje = "usado";
        assertEquals("invalid_grant", assertThrows(OAuthException.class, () -> service.token(new SolicitudToken(
                "authorization_code", "web", null, "c", "https://app.test/cb",
                "dBjftJeZ4CVP-1B0FVy-q6rgLKPN7qsuqMPGdV-2OF8", null), null, null)).getError());
    }

    @Test
    void un_refresh_reutilizado_se_rechaza_y_queda_en_la_bitacora() {
        assertThrows(OAuthException.class, () -> service.token(new SolicitudToken("refresh_token", "web", null, null,
                null, null, "viejo"), null, null));
        assertTrue(central.eventos.contains("otro"));
    }

    @Test
    void un_token_emitido_antes_de_tokens_validos_desde_ya_no_sirve() {
        AccesoService.RespuestaToken t = service.token(new SolicitudToken("authorization_code", "web", null, "codigo",
                "https://app.test/cb", "dBjftJeZ4CVP-1B0FVy-q6rgLKPN7qsuqMPGdV-2OF8", null), null, null);
        central.tokensValidosDesde = AHORA.plusSeconds(1);   // p. ej., cambió la contraseña
        AccesoService otro = new AccesoService(central, new ContrasenasFalsas(), firma, null, (o, u) -> { },
                "serlogin-erp", Clock.fixed(AHORA, ZoneOffset.UTC));
        assertTrue(otro.validar(t.accessToken()).isEmpty());
    }
}

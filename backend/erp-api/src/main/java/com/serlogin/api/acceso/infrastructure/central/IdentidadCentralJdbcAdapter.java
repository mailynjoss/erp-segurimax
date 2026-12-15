package com.serlogin.api.acceso.infrastructure.central;

import com.serlogin.api.acceso.application.out.IdentidadCentralPort;
import com.serlogin.api.acceso.application.out.ReplicaCentralPort;
import com.serlogin.api.acceso.application.out.ReplicaRegistryPort.OrganizacionReplica;
import com.serlogin.api.acceso.application.out.ReplicaRegistryPort.UsuarioReplica;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

import java.sql.Array;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.Instant;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.function.Supplier;

/**
 * serlogin_central por JDBC, con el rol central_api. Las funciones app.* y oauth.* son SECURITY DEFINER y se llaman
 * sin contexto (son las que sirven antes de saber quién es). Todo lo demás corre en una transacción que primero
 * declara app.org_id y app.usuario_id, porque las tablas tienen seguridad por fila forzada.
 */
@Component
public class IdentidadCentralJdbcAdapter implements IdentidadCentralPort, ReplicaCentralPort {

    private final JdbcClient jdbc;
    private final TransactionTemplate tx;
    private final String aplicacion;
    private final long orgPlataforma;
    private volatile Long appId;

    public IdentidadCentralJdbcAdapter(@Qualifier("central") JdbcClient jdbc, @Qualifier("central") TransactionTemplate tx,
                                       org.springframework.core.env.Environment env) {
        this.jdbc = jdbc;
        this.tx = tx;
        this.aplicacion = env.getProperty("acceso.aplicacion", "serlogin-erp");
        this.orgPlataforma = Long.parseLong(env.getProperty("erp.org-plataforma", "1"));
    }

    /**
     * Id de la aplicación (acceso.aplicacion). central.aplicacion solo la puede leer la plataforma (política
     * solo_plataforma), así que se lee una vez con el contexto de SERLOGIN y se guarda.
     */
    private long appId() {
        Long id = appId;
        if (id == null) {
            id = enContexto(orgPlataforma, null, () -> jdbc.sql("SELECT app_id FROM central.aplicacion WHERE codigo = ?")
                    .param(aplicacion).query(Long.class).optional()
                    .orElseThrow(() -> new IllegalStateException("No existe la aplicación " + aplicacion + " en central")));
            appId = id;
        }
        return id;
    }

    private <T> T enContexto(long orgId, Long usuarioId, Supplier<T> trabajo) {
        return tx.execute(estado -> {
            jdbc.sql("SELECT set_config('app.org_id', ?, true), set_config('app.usuario_id', ?, true)")
                    .param(Long.toString(orgId)).param(usuarioId == null ? "" : usuarioId.toString())
                    .query((rs, n) -> 1).list();
            return trabajo.get();
        });
    }

    private <T> T enTransaccion(Supplier<T> trabajo) {
        return tx.execute(estado -> trabajo.get());
    }

    // ── Login ──

    @Override
    public List<CuentaLogin> buscarLogin(String email) {
        return jdbc.sql("""
                        SELECT usuario_id, org_id, persona_id, hash_password, estado, debe_cambiar, bloqueada_hasta
                        FROM app.login_buscar(?::citext) ORDER BY org_id""")
                .param(email)
                .query((rs, n) -> new CuentaLogin(rs.getLong("usuario_id"), rs.getLong("org_id"),
                        rs.getLong("persona_id"), rs.getString("hash_password"), rs.getString("estado"),
                        rs.getBoolean("debe_cambiar"), instante(rs, "bloqueada_hasta")))
                .list();
    }

    @Override
    public void loginExitoso(long personaId) {
        jdbc.sql("SELECT app.login_exitoso(?)").param(personaId).query((rs, n) -> 1).list();
    }

    @Override
    public Instant loginFallido(long personaId) {
        // Devuelve null mientras no se bloquee: se lee como lista para aceptar el valor nulo.
        return enTransaccion(() -> jdbc.sql("SELECT app.login_fallido(?) AS hasta").param(personaId)
                .query((rs, n) -> Optional.ofNullable(instante(rs, "hasta"))).single().orElse(null));
    }

    @Override
    public boolean mfaActiva(long personaId) {
        return Boolean.TRUE.equals(jdbc.sql("SELECT app.mfa_activa(?)").param(personaId).query(Boolean.class).single());
    }

    @Override
    public UUID crearSesion(long personaId, long usuarioId, long orgId, String ip, String userAgent, int horas) {
        return enContexto(orgId, usuarioId, () -> {
            UUID sesion = jdbc.sql("""
                            INSERT INTO oauth.sesion (persona_id, ip, user_agent, expira_en)
                            VALUES (?, ?::inet, ?, now() + make_interval(hours => ?))
                            RETURNING sesion_id""")
                    .param(personaId).param(ip).param(userAgent).param(horas)
                    .query(UUID.class).single();
            evento("login", usuarioId, sesion, ip, userAgent, null);
            return sesion;
        });
    }

    @Override
    public Optional<Long> personaDeSesion(UUID sesionId) {
        return enTransaccion(() -> jdbc.sql("SELECT persona_id FROM app.sesion_buscar(?)").param(sesionId)
                .query(Long.class).optional());
    }

    @Override
    public Optional<Long> usuarioDePersonaEnOrg(long personaId, long orgId) {
        return enContexto(orgId, null, () -> jdbc.sql("""
                        SELECT u.usuario_id FROM central.usuario u
                        JOIN central.organizacion o ON o.org_id = u.org_id
                        WHERE u.persona_id = ? AND u.org_id = ? AND u.estado = 'activo' AND u.deleted_at IS NULL
                          AND o.estado = 'activa' AND o.deleted_at IS NULL""")
                .param(personaId).param(orgId).query(Long.class).optional());
    }

    // ── Clientes, códigos y refresh tokens ──

    @Override
    public Optional<ClienteOAuth> buscarCliente(String clientId) {
        if (clientId == null || clientId.isBlank()) {
            return Optional.empty();
        }
        return jdbc.sql("""
                        SELECT cliente_id, app_id, confidencial, client_secret_hash, grant_types, scopes, estado, redirect_uris
                        FROM app.cliente_oauth_buscar(?)""")
                .param(clientId)
                .query((rs, n) -> new ClienteOAuth(rs.getLong("cliente_id"), rs.getLong("app_id"),
                        rs.getBoolean("confidencial"), rs.getString("client_secret_hash"),
                        conjunto(rs.getArray("grant_types")), conjunto(rs.getArray("scopes")), rs.getString("estado"),
                        conjunto(rs.getArray("redirect_uris"))))
                .optional();
    }

    @Override
    public void guardarCodigo(long clienteId, long usuarioId, long orgId, String codigoHash, String redirectUri,
                              String[] scopes, String codeChallenge, UUID sesionId, Instant expira) {
        enContexto(orgId, usuarioId, () -> jdbc.sql("""
                        INSERT INTO oauth.codigo_autorizacion
                            (cliente_id, usuario_id, codigo_hash, redirect_uri, scopes, code_challenge, sesion_id, expira_en)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?)""")
                .param(clienteId).param(usuarioId).param(codigoHash).param(redirectUri).param(textos(scopes))
                .param(codeChallenge).param(sesionId).param(Timestamp.from(expira))
                .update());
    }

    @Override
    public CanjeCodigo canjearCodigo(long clienteId, String codigoHash, String redirectUri, String codeVerifier) {
        return enTransaccion(() -> jdbc.sql("""
                        SELECT resultado, usuario, organizacion, scopes_otorgados, sesion
                        FROM oauth.codigo_canjear(?, ?, ?, ?)""")
                .param(clienteId).param(codigoHash).param(redirectUri).param(codeVerifier)
                .query((rs, n) -> new CanjeCodigo(rs.getString("resultado"), largo(rs, "usuario"),
                        largo(rs, "organizacion"), arreglo(rs.getArray("scopes_otorgados")),
                        rs.getObject("sesion", UUID.class)))
                .single());
    }

    @Override
    public void guardarRefresh(long clienteId, long usuarioId, long orgId, String valorHash, String[] scopes,
                               Instant expira, UUID sesionId) {
        enContexto(orgId, usuarioId, () -> jdbc.sql("""
                        INSERT INTO oauth.refresh_token (cliente_id, usuario_id, valor_hash, scopes, expira_en, sesion_id)
                        VALUES (?, ?, ?, ?, ?, ?)""")
                .param(clienteId).param(usuarioId).param(valorHash).param(textos(scopes))
                .param(Timestamp.from(expira)).param(sesionId)
                .update());
    }

    @Override
    public RotacionRefresh rotarRefresh(long clienteId, String valorHash, String nuevoHash, Instant expira) {
        return enTransaccion(() -> {
            record Fila(String resultado, Long tokenNuevo, Long usuario, Long organizacion) {
            }
            Fila f = jdbc.sql("SELECT resultado, token_nuevo, usuario, organizacion FROM oauth.rotar_refresh(?, ?, ?, ?)")
                    .param(clienteId).param(valorHash).param(nuevoHash).param(Timestamp.from(expira))
                    .query((rs, n) -> new Fila(rs.getString("resultado"), largo(rs, "token_nuevo"),
                            largo(rs, "usuario"), largo(rs, "organizacion")))
                    .single();
            if (!"ok".equals(f.resultado()) || f.tokenNuevo() == null) {
                return new RotacionRefresh(f.resultado(), f.usuario(), f.organizacion(), new String[0], null);
            }
            // El token nuevo hereda scopes y sesión del anterior; se leen con el contexto de su dueño.
            jdbc.sql("SELECT set_config('app.org_id', ?, true), set_config('app.usuario_id', ?, true)")
                    .param(f.organizacion().toString()).param(f.usuario().toString()).query((rs, n) -> 1).list();
            return jdbc.sql("SELECT scopes, sesion_id FROM oauth.refresh_token WHERE token_id = ?")
                    .param(f.tokenNuevo())
                    .query((rs, n) -> new RotacionRefresh(f.resultado(), f.usuario(), f.organizacion(),
                            arreglo(rs.getArray("scopes")), rs.getObject("sesion_id", UUID.class)))
                    .single();
        });
    }

    // ── Cuenta ──

    @Override
    public DatosCuenta datosCuenta(long usuarioId, long orgId, String app) {
        long idApp = appId();
        return enContexto(orgId, usuarioId, () -> {
            Set<String> permisos = new HashSet<>(jdbc.sql("""
                            SELECT v.permiso FROM central.v_permiso_usuario v
                            WHERE v.usuario_id = ? AND v.org_id = ? AND v.app_id = ?""")
                    .param(usuarioId).param(orgId).param(idApp).query(String.class).list());
            return jdbc.sql("""
                            SELECT u.uuid, o.slug, o.nombre AS org_nombre, o.tipo, p.nombres, p.email
                            FROM central.usuario u
                            JOIN central.persona p ON p.persona_id = u.persona_id
                            JOIN central.organizacion o ON o.org_id = u.org_id
                            WHERE u.usuario_id = ? AND u.org_id = ?""")
                    .param(usuarioId).param(orgId)
                    .query((rs, n) -> new DatosCuenta(usuarioId, rs.getObject("uuid", UUID.class), orgId,
                            rs.getString("slug"), rs.getString("org_nombre"), "serlogin".equals(rs.getString("tipo")),
                            rs.getString("nombres"), rs.getString("email"), permisos))
                    .single();
        });
    }

    @Override
    public Optional<CuentaPorUuid> cuentaPorUuid(UUID uuid, long orgId) {
        return enContexto(orgId, null, () -> jdbc.sql("""
                        SELECT u.usuario_id, u.tokens_validos_desde FROM central.usuario u
                        JOIN central.organizacion o ON o.org_id = u.org_id
                        WHERE u.uuid = ? AND u.org_id = ? AND u.estado = 'activo' AND u.deleted_at IS NULL
                          AND o.estado = 'activa' AND o.deleted_at IS NULL""")
                .param(uuid).param(orgId)
                .query((rs, n) -> new CuentaPorUuid(rs.getLong("usuario_id"), instante(rs, "tokens_validos_desde")))
                .optional());
    }

    @Override
    public void cerrarSesion(UUID sesionId, long usuarioId, long orgId) {
        enContexto(orgId, usuarioId, () -> {
            int n = jdbc.sql("UPDATE oauth.sesion SET revocada_en = now() WHERE sesion_id = ? AND revocada_en IS NULL")
                    .param(sesionId).update();
            if (n > 0) {
                evento("logout", usuarioId, sesionId, null, null, null);
            }
            return n;
        });
    }

    @Override
    public void registrarEvento(String tipo, long usuarioId, long orgId, UUID sesionId, String ip, String userAgent,
                                String descripcion) {
        evento(tipo, usuarioId, sesionId, ip, userAgent, descripcion);
    }

    private void evento(String tipo, long usuarioId, UUID sesionId, String ip, String userAgent, String descripcion) {
        long idApp = appId();
        jdbc.sql("SELECT app.evento_registrar(?, ?, ?, ?, ?::inet, ?, ?)")
                .param(tipo).param(usuarioId).param(idApp).param(sesionId).param(ip).param(userAgent)
                .param(descripcion)
                .query((rs, n) -> 1).list();
    }

    @Override
    public Map<String, String> parametros() {
        Map<String, String> m = new HashMap<>();
        jdbc.sql("SELECT clave, valor FROM central.parametro_config WHERE org_id IS NULL")
                .query((ResultSet rs) -> {
                    m.put(rs.getString("clave"), rs.getString("valor"));
                });
        return m;
    }

    @Override
    public List<String> historialClaves(long personaId, int cantidad) {
        return jdbc.sql("SELECT app.clave_historial(?, ?)").param(personaId).param(cantidad).query(String.class).list();
    }

    @Override
    public void cambiarClave(long personaId, String hashNuevo, boolean forzarCambio) {
        enTransaccion(() -> jdbc.sql("SELECT app.clave_cambiar(?, ?, ?)")
                .param(personaId).param(hashNuevo).param(forzarCambio).query(Boolean.class).single());
    }

    // ── Claves de firma ──

    @Override
    public Optional<ClaveFirma> claveFirmaActiva() {
        return jdbc.sql("SELECT kid, algoritmo, clave_privada_cifrada FROM app.clave_firma_activa()")
                .query((rs, n) -> new ClaveFirma(rs.getString("kid"), rs.getString("algoritmo"),
                        rs.getString("clave_privada_cifrada")))
                .optional();
    }

    @Override
    public List<ClavePublica> clavesPublicas() {
        return jdbc.sql("SELECT kid, algoritmo, clave_publica, estado FROM app.clave_firma_publicas()")
                .query((rs, n) -> new ClavePublica(rs.getString("kid"), rs.getString("algoritmo"),
                        rs.getString("clave_publica"), rs.getString("estado")))
                .list();
    }

    @Override
    public void rotarClaveFirma(String kid, String algoritmo, String clavePublica, String clavePrivadaCifrada) {
        enTransaccion(() -> jdbc.sql("SELECT app.clave_firma_rotar(?, ?, ?, ?)")
                .param(kid).param(algoritmo).param(clavePublica).param(clavePrivadaCifrada)
                .query(Long.class).single());
    }

    // ── Réplica (1.7) ──

    @Override
    public OrganizacionReplica organizacion(long orgId) {
        return jdbc.sql("SELECT org_id, slug, nombre, tipo, estado FROM app.replica_organizacion(?)")
                .param(orgId)
                .query((rs, n) -> new OrganizacionReplica(rs.getLong("org_id"), rs.getString("slug"),
                        rs.getString("nombre"), rs.getString("tipo"), rs.getString("estado")))
                .single();
    }

    @Override
    public UsuarioReplica usuario(long usuarioId) {
        return jdbc.sql("SELECT usuario_id, org_id, nombres, email, estado FROM app.replica_usuario(?)")
                .param(usuarioId)
                .query((rs, n) -> new UsuarioReplica(rs.getLong("usuario_id"), rs.getLong("org_id"),
                        rs.getString("nombres"), rs.getString("email"), rs.getString("estado")))
                .single();
    }

    // ── Conversión ──

    private static Instant instante(ResultSet rs, String columna) throws SQLException {
        Timestamp t = rs.getTimestamp(columna);
        return t == null ? null : t.toInstant();
    }

    private static Long largo(ResultSet rs, String columna) throws SQLException {
        long v = rs.getLong(columna);
        return rs.wasNull() ? null : v;
    }

    private static String[] arreglo(Array a) throws SQLException {
        return a == null ? new String[0] : (String[]) a.getArray();
    }

    private static Set<String> conjunto(Array a) throws SQLException {
        return new HashSet<>(Arrays.asList(arreglo(a)));
    }

    // Un text[] de PostgreSQL como parámetro: el driver lo acepta como String[] con el tipo explícito.
    private static Object textos(String[] valores) {
        return new org.springframework.jdbc.core.SqlParameterValue(java.sql.Types.ARRAY,
                valores == null ? new String[0] : valores);
    }
}

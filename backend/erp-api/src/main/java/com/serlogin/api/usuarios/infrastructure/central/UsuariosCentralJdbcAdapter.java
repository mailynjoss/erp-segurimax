package com.serlogin.api.usuarios.infrastructure.central;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.ConflictException;
import com.serlogin.api.shared.jdbc.ErroresBase;
import com.serlogin.api.usuarios.application.out.UsuariosCentralPort;
import com.serlogin.api.usuarios.domain.NuevaCuenta;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.core.env.Environment;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionTemplate;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.function.Supplier;

/** Cuentas y roles en serlogin_central con el contexto de quien administra. */
@Component
public class UsuariosCentralJdbcAdapter implements UsuariosCentralPort {

    private static final Map<String, String> MENSAJES = Map.of(
            "uq_usuario_persona_org", "La persona ya tiene una cuenta en esa organización");

    private final JdbcClient jdbc;
    private final TransactionTemplate tx;
    private final String aplicacion;

    public UsuariosCentralJdbcAdapter(@Qualifier("central") JdbcClient jdbc, @Qualifier("central") TransactionTemplate tx,
                                      Environment env) {
        this.jdbc = jdbc;
        this.tx = tx;
        this.aplicacion = env.getProperty("acceso.aplicacion", "serlogin-erp");
    }

    private <T> T con(Contexto c, Supplier<T> trabajo) {
        try {
            return tx.execute(estado -> {
                jdbc.sql("SELECT set_config('app.org_id', ?, true), set_config('app.usuario_id', ?, true)")
                        .param(Long.toString(c.orgId())).param(c.usuarioId() == null ? "" : c.usuarioId().toString())
                        .query((rs, n) -> 1).list();
                return trabajo.get();
            });
        } catch (DataAccessException e) {
            throw ErroresBase.traducir(e, MENSAJES);
        }
    }

    private static final String CUENTAS = """
            SELECT u.usuario_id, u.org_id, p.nombres, p.email, p.tipo_documento, p.documento, u.estado,
                   r.rol_id, r.nombre AS rol, r.descripcion, r.org_id IS NULL AS global
            FROM central.usuario u
            JOIN central.persona p ON p.persona_id = u.persona_id
            LEFT JOIN central.usuario_rol ur ON ur.usuario_id = u.usuario_id AND ur.vigente_desde <= now()
                 AND coalesce(ur.vigente_hasta, 'infinity') > now()
            LEFT JOIN central.rol r ON r.rol_id = ur.rol_id
            WHERE u.deleted_at IS NULL
            """;

    private List<Cuenta> leer(String filtro, Object valor) {
        Map<Long, Cuenta> cuentas = new LinkedHashMap<>();
        jdbc.sql(CUENTAS + filtro + " ORDER BY p.nombres, u.usuario_id, r.nombre").param(valor)
                .query((java.sql.ResultSet rs) -> {
                    long id = rs.getLong("usuario_id");
                    Cuenta cta = cuentas.computeIfAbsent(id, k -> {
                        try {
                            return new Cuenta(id, rs.getLong("org_id"), rs.getString("nombres"), rs.getString("email"),
                                    rs.getString("tipo_documento"), rs.getString("documento"), rs.getString("estado"),
                                    new ArrayList<>());
                        } catch (java.sql.SQLException e) {
                            throw new IllegalStateException(e);
                        }
                    });
                    long rol = rs.getLong("rol_id");
                    if (!rs.wasNull()) {
                        cta.roles().add(new Rol(rol, rs.getString("rol"), rs.getString("descripcion"), rs.getBoolean("global")));
                    }
                });
        return cuentas.values().stream()
                .map(c -> new Cuenta(c.usuarioId(), c.orgId(), c.nombres(), c.email(), c.tipoDocumento(), c.documento(),
                        c.estado(), List.copyOf(c.roles())))
                .toList();
    }

    @Override
    public List<Cuenta> cuentas(Contexto c, long orgId) {
        return con(c, () -> leer(" AND u.org_id = ?", orgId));
    }

    @Override
    public Optional<Cuenta> cuenta(Contexto c, long usuarioId) {
        return con(c, () -> leer(" AND u.usuario_id = ?", usuarioId).stream().findFirst());
    }

    @Override
    public List<Rol> roles(Contexto c, long orgId) {
        return con(c, () -> jdbc.sql("""
                        SELECT r.rol_id, r.nombre, r.descripcion, r.org_id IS NULL AS global
                        FROM central.rol r JOIN central.aplicacion a ON a.app_id = r.app_id
                        WHERE a.codigo = ? AND r.activo AND (r.org_id IS NULL OR r.org_id = ?)
                        ORDER BY r.org_id NULLS LAST, r.nombre""")
                .param(aplicacion).param(orgId)
                .query((rs, n) -> new Rol(rs.getLong("rol_id"), rs.getString("nombre"), rs.getString("descripcion"),
                        rs.getBoolean("global")))
                .list());
    }

    @Override
    public Creada crear(Contexto c, long orgId, NuevaCuenta cuenta, String hashClave) {
        return con(c, () -> {
            Long persona = jdbc.sql("SELECT central.persona_asegurar(?, ?, ?, ?::citext)")
                    .param(cuenta.tipoDocumento()).param(cuenta.documento()).param(cuenta.nombres()).param(cuenta.email())
                    .query((rs, n) -> {
                        long v = rs.getLong(1);
                        return rs.wasNull() ? Optional.<Long>empty() : Optional.of(v);
                    }).single().orElse(null);
            if (persona == null) {
                throw new ConflictException("Ya existe una persona con ese documento y otro correo");
            }
            long usuario = jdbc.sql("INSERT INTO central.usuario (persona_id, org_id) VALUES (?, ?) RETURNING usuario_id")
                    .param(persona).param(orgId).query(Long.class).single();
            // Solo la primera cuenta de la persona recibe credencial: con otra ya existente, conserva su contraseña.
            int credencial = jdbc.sql("""
                            INSERT INTO central.credencial (persona_id, hash_password, debe_cambiar)
                            SELECT ?, ?, TRUE WHERE NOT EXISTS (SELECT 1 FROM central.credencial WHERE persona_id = ?)""")
                    .param(persona).param(hashClave).param(persona).update();
            for (Long rol : cuenta.roles()) {
                jdbc.sql("INSERT INTO central.usuario_rol (usuario_id, rol_id) VALUES (?, ?)").param(usuario).param(rol).update();
            }
            return new Creada(usuario, credencial > 0);
        });
    }

    @Override
    public void cambiarRoles(Contexto c, long usuarioId, List<Long> roles) {
        con(c, () -> {
            jdbc.sql("""
                            UPDATE central.usuario_rol SET vigente_hasta = now()
                            WHERE usuario_id = ? AND coalesce(vigente_hasta, 'infinity') > now() AND NOT (rol_id = ANY (?))""")
                    .param(usuarioId).param(roles.toArray(new Long[0])).update();
            for (Long rol : roles) {
                jdbc.sql("""
                                INSERT INTO central.usuario_rol (usuario_id, rol_id)
                                SELECT ?, ? WHERE NOT EXISTS (SELECT 1 FROM central.usuario_rol WHERE usuario_id = ? AND rol_id = ?
                                    AND vigente_desde <= now() AND coalesce(vigente_hasta, 'infinity') > now())""")
                        .param(usuarioId).param(rol).param(usuarioId).param(rol).update();
            }
            return null;
        });
    }

    @Override
    public void cambiarEstado(Contexto c, long usuarioId, String estado) {
        // Al desactivar, tokens_validos_desde invalida los tokens ya emitidos de esa cuenta.
        con(c, () -> jdbc.sql("""
                        UPDATE central.usuario SET estado = ?,
                            tokens_validos_desde = CASE WHEN ? <> 'activo' THEN now() ELSE tokens_validos_desde END
                        WHERE usuario_id = ?""")
                .param(estado).param(estado).param(usuarioId).update());
    }
}

package com.serlogin.api.archivo.infrastructure.jdbc;

import com.serlogin.api.archivo.application.out.ArchivosRepositoryPort;
import com.serlogin.api.archivo.domain.Entidad;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.shared.jdbc.ContextoJdbc;
import com.serlogin.api.shared.jdbc.ErroresBase;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.util.List;
import java.util.Optional;
import java.util.function.Supplier;

@Component
public class ArchivosJdbcAdapter implements ArchivosRepositoryPort {

    private final JdbcClient jdbc;

    public ArchivosJdbcAdapter(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    private <T> T con(Contexto c, Supplier<T> trabajo) {
        ContextoJdbc.declarar(jdbc, c);
        try {
            return trabajo.get();
        } catch (DataAccessException e) {
            throw ErroresBase.traducir(e);
        }
    }

    @Override
    @Transactional(readOnly = true)
    public Optional<Registro> registro(Contexto c, Entidad entidad, long id) {
        String sql = switch (entidad) {
            case ORDEN_TRABAJO -> "SELECT org_id, estado IN ('abierta', 'en_proceso') FROM ordenes.orden_trabajo WHERE orden_id = ?";
            case COMPRA -> "SELECT org_id, estado <> 'anulada' FROM inventario.compra WHERE compra_id = ?";
            case VEHICULO -> "SELECT org_id, deleted_at IS NULL FROM flota.vehiculo WHERE vehiculo_id = ?";
        };
        return con(c, () -> jdbc.sql(sql).param(id)
                .query((rs, n) -> new Registro(rs.getLong(1), rs.getBoolean(2))).optional());
    }

    @Override
    @Transactional
    public long guardar(Contexto c, long orgId, Entidad entidad, long entidadId, String clave, String nombre, String mime,
                        long bytes) {
        return con(c, () -> jdbc.sql("""
                        INSERT INTO comun.archivo (org_id, entidad, entidad_id, url, nombre, mime, bytes, subido_por)
                        VALUES (?, ?, ?, ?, ?, ?, ?, (SELECT usuario_id FROM registry.usuario WHERE usuario_id = ? AND org_id = ?))
                        RETURNING archivo_id""")
                .param(orgId).param(entidad.codigo()).param(entidadId).param(clave).param(nombre).param(mime).param(bytes)
                .param(c.usuarioId()).param(orgId)
                .query(Long.class).single());
    }

    @Override
    @Transactional
    public void marcarActa(Contexto c, long ordenId, long archivoId) {
        con(c, () -> jdbc.sql("UPDATE ordenes.orden_trabajo SET acta_archivo_id = ? WHERE orden_id = ?")
                .param(archivoId).param(ordenId).update());
    }

    private static final String SELECT = """
            SELECT archivo_id, org_id, entidad, entidad_id, url, nombre, mime, bytes, subido_por, created_at
            FROM comun.archivo
            """;

    private static Archivo archivo(ResultSet rs, int n) throws SQLException {
        long subido = rs.getLong("subido_por");
        Long subidoPor = rs.wasNull() ? null : subido;
        Timestamp t = rs.getTimestamp("created_at");
        return new Archivo(rs.getLong("archivo_id"), rs.getLong("org_id"), rs.getString("entidad"),
                rs.getLong("entidad_id"), rs.getString("url"), rs.getString("nombre"), rs.getString("mime"),
                rs.getLong("bytes"), subidoPor, t == null ? null : t.toInstant());
    }

    @Override
    @Transactional(readOnly = true)
    public List<Archivo> listar(Contexto c, Entidad entidad, long entidadId) {
        return con(c, () -> jdbc.sql(SELECT + " WHERE entidad = ? AND entidad_id = ? ORDER BY archivo_id")
                .param(entidad.codigo()).param(entidadId).query(ArchivosJdbcAdapter::archivo).list());
    }

    @Override
    @Transactional(readOnly = true)
    public Optional<Archivo> archivo(Contexto c, long archivoId) {
        return con(c, () -> jdbc.sql(SELECT + " WHERE archivo_id = ?").param(archivoId)
                .query(ArchivosJdbcAdapter::archivo).optional());
    }

    @Override
    @Transactional
    public void borrar(Contexto c, long archivoId) {
        con(c, () -> {
            jdbc.sql("UPDATE ordenes.orden_trabajo SET acta_archivo_id = NULL WHERE acta_archivo_id = ?")
                    .param(archivoId).update();
            return jdbc.sql("DELETE FROM comun.archivo WHERE archivo_id = ?").param(archivoId).update();
        });
    }
}

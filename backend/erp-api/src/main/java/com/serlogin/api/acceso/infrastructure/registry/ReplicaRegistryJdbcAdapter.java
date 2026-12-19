package com.serlogin.api.acceso.infrastructure.registry;

import com.serlogin.api.acceso.application.out.ReplicaRegistryPort;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

/**
 * Escribe la réplica en serlogin_erp. registry solo lo escribe la plataforma (política escritura_plataforma), así que
 * se declara como contexto la organización SERLOGIN (erp.org-plataforma, el mismo id en las dos bases). Es un upsert:
 * repetirlo no cambia nada y deja sincronizado_en al día.
 */
@Component
public class ReplicaRegistryJdbcAdapter implements ReplicaRegistryPort {

    private final JdbcClient jdbc;
    private final long orgPlataforma;

    public ReplicaRegistryJdbcAdapter(JdbcClient jdbc, @Value("${erp.org-plataforma:1}") long orgPlataforma) {
        this.jdbc = jdbc;
        this.orgPlataforma = orgPlataforma;
    }

    @Override
    @Transactional
    public void replicar(OrganizacionReplica o, UsuarioReplica u) {
        jdbc.sql("SELECT set_config('app.org_id', ?, true), set_config('app.usuario_id', '', true)")
                .param(Long.toString(orgPlataforma)).query((rs, n) -> 1).list();
        jdbc.sql("""
                        INSERT INTO registry.organizacion (org_id, slug, nombre, tipo, estado, sincronizado_en)
                        VALUES (?, ?, ?, ?, ?, now())
                        ON CONFLICT (org_id) DO UPDATE SET slug = EXCLUDED.slug, nombre = EXCLUDED.nombre,
                            tipo = EXCLUDED.tipo, estado = EXCLUDED.estado, sincronizado_en = now()""")
                .param(o.orgId()).param(o.slug()).param(o.nombre()).param(o.tipo()).param(o.estado())
                .update();
        jdbc.sql("""
                        INSERT INTO registry.usuario (usuario_id, org_id, nombres, email, estado, sincronizado_en)
                        VALUES (?, ?, ?, ?, ?, now())
                        ON CONFLICT (usuario_id) DO UPDATE SET org_id = EXCLUDED.org_id, nombres = EXCLUDED.nombres,
                            email = EXCLUDED.email, estado = EXCLUDED.estado, sincronizado_en = now()""")
                .param(u.usuarioId()).param(u.orgId()).param(u.nombres()).param(u.email()).param(u.estado())
                .update();
    }
}

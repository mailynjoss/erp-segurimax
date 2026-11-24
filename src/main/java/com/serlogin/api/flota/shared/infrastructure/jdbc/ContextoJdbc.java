package com.serlogin.api.flota.shared.infrastructure.jdbc;

import com.serlogin.api.flota.shared.application.Contexto;
import org.springframework.jdbc.core.JdbcTemplate;

/**
 * Declara en la base quién actúa. Hay que llamarlo DENTRO de una transacción y antes de la consulta:
 * el valor es local a la transacción (el "true" de set_config), nunca de sesión, porque con un pool de
 * conexiones un valor de sesión pasaría de un usuario al siguiente. Sin esto, la seguridad por fila
 * no devuelve ninguna fila.
 */
public final class ContextoJdbc {

    private ContextoJdbc() {
    }

    public static void declarar(JdbcTemplate jdbc, Contexto contexto) {
        jdbc.queryForList("SELECT set_config('app.org_id', ?, true), set_config('app.usuario_id', ?, true)",
                Long.toString(contexto.orgId()),
                contexto.usuarioId() == null ? "" : contexto.usuarioId().toString());
    }
}

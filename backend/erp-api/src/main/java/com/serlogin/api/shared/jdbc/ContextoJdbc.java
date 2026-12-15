package com.serlogin.api.shared.jdbc;

import com.serlogin.api.flota.shared.application.Contexto;
import org.springframework.jdbc.core.simple.JdbcClient;

/**
 * Declara en serlogin_erp quién actúa, igual que ContextoJpa de flota pero para JdbcClient. Se llama dentro de una
 * transacción y antes de cualquier consulta: el valor es local a la transacción (el "true" de set_config). Sin
 * esto, la seguridad por fila no devuelve ninguna fila.
 */
public final class ContextoJdbc {

    private ContextoJdbc() {
    }

    public static void declarar(JdbcClient jdbc, Contexto contexto) {
        jdbc.sql("SELECT set_config('app.org_id', ?, true), set_config('app.usuario_id', ?, true)")
                .param(Long.toString(contexto.orgId()))
                .param(contexto.usuarioId() == null ? "" : contexto.usuarioId().toString())
                .query((rs, n) -> 1).list();
    }
}

package com.serlogin.api.flota.shared.infrastructure.jpa;

import com.serlogin.api.flota.shared.application.Contexto;
import jakarta.persistence.EntityManager;

/**
 * Declara en la base quién actúa. Hay que llamarlo DENTRO de una transacción y antes de la consulta:
 * el valor es local a la transacción (el "true" de set_config), nunca de sesión, porque con un pool de
 * conexiones un valor de sesión pasaría de un usuario al siguiente. Sin esto, la seguridad por fila
 * no devuelve ninguna fila.
 */
public final class ContextoJpa {

    private ContextoJpa() {
    }

    public static void declarar(EntityManager entityManager, Contexto contexto) {
        entityManager.createNativeQuery("SELECT set_config('app.org_id', ?1, true), set_config('app.usuario_id', ?2, true)")
                .setParameter(1, Long.toString(contexto.orgId()))
                .setParameter(2, contexto.usuarioId() == null ? "" : contexto.usuarioId().toString())
                .getResultList();
    }
}

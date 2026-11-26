package com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa.Estado;
import com.serlogin.api.flota.shared.BaseLocalDisponible;
import com.serlogin.api.flota.shared.application.Contexto;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Contra la base local (rol serlogin_app, con seguridad por fila y la semilla sintética: cooperativas 1 y 2,
 * SERLOGIN 3). Lee registry.v_cooperativa. Si la base no está disponible, las pruebas se omiten. Lo que escribe
 * la prueba de las inactivas se deshace al final.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.NONE)
@ExtendWith(BaseLocalDisponible.class)
class CooperativaJpaAdapterTest {

    private static final Contexto COOP_1 = Contexto.cooperativa(1L);
    private static final Contexto COOP_2 = Contexto.cooperativa(2L);
    private static final Contexto SERLOGIN = Contexto.plataforma(3L);

    @Autowired
    private CooperativaJpaAdapter adapter;

    @Autowired
    private JdbcTemplate jdbc;

    @Autowired
    private TransactionTemplate transaccion;

    private static List<Long> ids(List<Cooperativa> lista) {
        return lista.stream().map(Cooperativa::getOrgId).toList();
    }

    @Test
    void serlogin_ve_las_cooperativas_cliente_y_no_se_ve_a_si_mismo() {
        List<Long> ids = ids(adapter.findAll(SERLOGIN, false));

        assertTrue(ids.contains(1L));
        assertTrue(ids.contains(2L));
        assertFalse(ids.contains(3L));
    }

    @Test
    void una_cooperativa_solo_se_ve_a_si_misma() {
        assertEquals(List.of(1L), ids(adapter.findAll(COOP_1, false)));
        assertEquals(List.of(2L), ids(adapter.findAll(COOP_2, false)));
    }

    @Test
    void findById_respeta_quien_pregunta() {
        assertEquals("coop-demo", adapter.findById(COOP_1, 1L).orElseThrow().getSlug());
        assertTrue(adapter.findById(COOP_1, 2L).isEmpty());
        assertTrue(adapter.findById(SERLOGIN, 2L).isPresent());
        assertTrue(adapter.findById(SERLOGIN, 3L).isEmpty());
        assertTrue(adapter.findById(SERLOGIN, 999L).isEmpty());
    }

    @Test
    void convierte_la_fila_a_dominio() {
        Cooperativa c = adapter.findById(SERLOGIN, 1L).orElseThrow();

        assertEquals("Cooperativa Demo", c.getNombre());
        assertEquals(Estado.ACTIVA, c.getEstado());
        assertTrue(c.isActiva());
    }

    @Test
    void una_organizacion_desconocida_no_ve_nada() {
        assertTrue(adapter.findAll(Contexto.cooperativa(999L), true).isEmpty());
    }

    @Test
    void las_suspendidas_solo_salen_si_se_piden() {
        transaccion.executeWithoutResult(estado -> {
            // Se escribe como SERLOGIN (solo la plataforma escribe la réplica) y se deshace al final.
            jdbc.queryForList("SELECT set_config('app.org_id', '3', true)");
            jdbc.update("INSERT INTO registry.organizacion(org_id,slug,nombre,tipo,estado) "
                    + "VALUES (900,'prueba-suspendida','Coop Suspendida de Prueba','cliente','suspendida')");

            assertFalse(ids(adapter.findAll(SERLOGIN, false)).contains(900L));
            assertTrue(ids(adapter.findAll(SERLOGIN, true)).contains(900L));
            assertEquals(Estado.SUSPENDIDA, adapter.findById(SERLOGIN, 900L).orElseThrow().getEstado());

            estado.setRollbackOnly();
        });
    }
}

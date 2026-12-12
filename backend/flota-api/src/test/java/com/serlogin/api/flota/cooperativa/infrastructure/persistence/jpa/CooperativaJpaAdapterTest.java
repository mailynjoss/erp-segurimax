package com.serlogin.api.flota.cooperativa.infrastructure.persistence.jpa;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa.Estado;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaConflictException;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaNotFoundException;
import com.serlogin.api.flota.shared.BaseLocalDisponible;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.ForbiddenException;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.ThreadLocalRandom;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Contra la base local (rol serlogin_app, con seguridad por fila y la semilla sintética: cooperativas 1 y 2,
 * SERLOGIN 3). Lee registry.v_cooperativa y escribe registry.organizacion. Si la base no está disponible, las
 * pruebas se omiten. Las de registrar y estados escriben de verdad (cada una con id y slug únicos; la base local es
 * sintética y se reinicia con "docker compose down -v"); la de las suspendidas se deshace al final.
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

    // ── registrar y estados (escriben de verdad en la base local: ids y slugs únicos por prueba) ──

    private static long idNuevo() {
        return 100_000 + ThreadLocalRandom.current().nextInt(900_000);
    }

    private static String slugNuevo() {
        return "t" + UUID.randomUUID().toString().replace("-", "").substring(0, 10);
    }

    private Cooperativa registrada(long id, String slug) {
        return adapter.add(SERLOGIN, Cooperativa.registrar(id, slug, "Coop " + slug));
    }

    @Test
    void add_registra_la_cooperativa_y_la_ve_ella_misma_y_serlogin() {
        long id = idNuevo();
        registrada(id, slugNuevo());

        assertEquals(id, adapter.findById(Contexto.cooperativa(id), id).orElseThrow().getOrgId());
        assertTrue(ids(adapter.findAll(SERLOGIN, false)).contains(id));
        assertTrue(adapter.findById(COOP_1, id).isEmpty());
    }

    @Test
    void add_con_un_org_id_repetido_da_conflicto() {
        long id = idNuevo();
        registrada(id, slugNuevo());

        assertThrows(CooperativaConflictException.class, () -> registrada(id, slugNuevo()));
    }

    @Test
    void add_con_un_slug_repetido_da_conflicto_sin_distinguir_mayusculas() {
        String slug = slugNuevo();
        registrada(idNuevo(), slug);

        assertThrows(CooperativaConflictException.class, () -> registrada(idNuevo(), slug));
        assertThrows(CooperativaConflictException.class, () -> registrada(idNuevo(), slug.toUpperCase()));
    }

    @Test
    void la_base_rechaza_que_una_cooperativa_registre_otra_aunque_el_servicio_no_lo_impida() {
        assertThrows(ForbiddenException.class,
                () -> adapter.add(COOP_1, Cooperativa.registrar(idNuevo(), slugNuevo(), "Intrusa")));
    }

    @Test
    void update_suspende_y_reactiva() {
        long id = idNuevo();
        Cooperativa c = registrada(id, slugNuevo());

        adapter.update(SERLOGIN, c.suspender());
        assertFalse(ids(adapter.findAll(SERLOGIN, false)).contains(id));
        assertEquals(Estado.SUSPENDIDA, adapter.findById(SERLOGIN, id).orElseThrow().getEstado());

        adapter.update(SERLOGIN, c.suspender().reactivar());
        assertTrue(ids(adapter.findAll(SERLOGIN, false)).contains(id));
    }

    @Test
    void update_a_baja_guarda_la_fecha_la_oculta_y_libera_el_slug() {
        long id = idNuevo();
        String slug = slugNuevo();
        Cooperativa c = registrada(id, slug);

        adapter.update(SERLOGIN, c.darDeBaja());

        assertTrue(adapter.findById(SERLOGIN, id).isEmpty());
        assertFalse(ids(adapter.findAll(SERLOGIN, true)).contains(id));
        Integer conFecha = transaccion.execute(estado -> {
            jdbc.queryForList("SELECT set_config('app.org_id', '3', true)");
            return jdbc.queryForObject(
                    "SELECT count(*) FROM registry.organizacion WHERE org_id = ? AND estado = 'baja' AND deleted_at IS NOT NULL",
                    Integer.class, id);
        });
        assertEquals(1, conFecha);
        assertEquals(slug, registrada(idNuevo(), slug).getSlug());
    }

    @Test
    void update_de_una_inexistente_o_ya_dada_de_baja_da_no_encontrado() {
        long id = idNuevo();
        Cooperativa c = registrada(id, slugNuevo());
        adapter.update(SERLOGIN, c.darDeBaja());

        assertThrows(CooperativaNotFoundException.class, () -> adapter.update(SERLOGIN, c.darDeBaja()));
        assertThrows(CooperativaNotFoundException.class,
                () -> adapter.update(SERLOGIN, Cooperativa.registrar(999_999_999L, "no-existe", "No existe")));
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

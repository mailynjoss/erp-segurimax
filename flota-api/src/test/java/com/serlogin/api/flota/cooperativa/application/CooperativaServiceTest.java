package com.serlogin.api.flota.cooperativa.application;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.cooperativa.application.in.command.RegisterCooperativaCommand;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa.Estado;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaConflictException;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaInvalidException;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaNotFoundException;
import com.serlogin.api.flota.cooperativa.infrastructure.memory.InMemoryCooperativaRepository;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.ForbiddenException;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class CooperativaServiceTest {

    private static final long CALCETA = 10L;
    private static final long CHONE = 11L;
    private static final long QUINCE_DE_ABRIL = 12L;
    private static final long SUSPENDIDA = 13L;

    private final Contexto serlogin = Contexto.plataforma(3L);
    private final Contexto calceta = Contexto.cooperativa(CALCETA);

    private CooperativaService servicio;

    @BeforeEach
    void preparar() {
        InMemoryCooperativaRepository repo = new InMemoryCooperativaRepository();
        repo.agregar(Cooperativa.rehydrate(CHONE, "chone", "Chone", Estado.ACTIVA));
        repo.agregar(Cooperativa.rehydrate(QUINCE_DE_ABRIL, "15-de-abril", "15 de Abril", Estado.ACTIVA));
        repo.agregar(Cooperativa.rehydrate(CALCETA, "calceta", "Calceta", Estado.ACTIVA));
        repo.agregar(Cooperativa.rehydrate(SUSPENDIDA, "vieja", "Coop Vieja", Estado.SUSPENDIDA));
        servicio = new CooperativaService(repo);
    }

    private static List<String> nombres(List<Cooperativa> lista) {
        return lista.stream().map(Cooperativa::getNombre).toList();
    }

    private Cooperativa registrar(Contexto contexto, long orgId, String slug, String nombre) {
        return servicio.register(new RegisterCooperativaCommand(contexto, orgId, slug, nombre));
    }

    // ── consultar y listar ─────────────────────────────────────────────

    @Test
    void serlogin_lista_las_cooperativas_activas_por_nombre() {
        assertEquals(List.of("15 de Abril", "Calceta", "Chone"), nombres(servicio.list(serlogin, false)));
    }

    @Test
    void listar_oculta_las_inactivas_salvo_que_se_pidan() {
        assertEquals(4, servicio.list(serlogin, true).size());
        assertTrue(nombres(servicio.list(serlogin, true)).contains("Coop Vieja"));
        assertFalse(nombres(servicio.list(serlogin, false)).contains("Coop Vieja"));
    }

    @Test
    void una_cooperativa_solo_se_ve_a_si_misma() {
        assertEquals(List.of("Calceta"), nombres(servicio.list(calceta, false)));
    }

    @Test
    void consultar_una_cooperativa_segun_quien_pregunta() {
        assertEquals("Chone", servicio.getById(serlogin, CHONE).getNombre());
        assertEquals("Calceta", servicio.getById(calceta, CALCETA).getNombre());
        assertThrows(CooperativaNotFoundException.class, () -> servicio.getById(calceta, CHONE));
        assertThrows(CooperativaNotFoundException.class, () -> servicio.getById(serlogin, 999L));
    }

    // ── registrar ──────────────────────────────────────────────────────

    @Test
    void serlogin_registra_una_cooperativa_nueva_activa_con_el_id_de_central() {
        Cooperativa nueva = registrar(serlogin, 20L, "portoviejo", "Portoviejo");

        assertEquals(20L, nueva.getOrgId());
        assertEquals(Estado.ACTIVA, nueva.getEstado());
        assertTrue(nombres(servicio.list(serlogin, false)).contains("Portoviejo"));
        assertEquals("Portoviejo", servicio.getById(Contexto.cooperativa(20L), 20L).getNombre());
    }

    @Test
    void una_cooperativa_no_puede_registrar_otra() {
        assertThrows(ForbiddenException.class, () -> registrar(calceta, 20L, "nueva", "Nueva"));
        assertThrows(CooperativaNotFoundException.class, () -> servicio.getById(serlogin, 20L));
    }

    @Test
    void registrar_con_datos_invalidos_lanza_error_y_no_guarda_nada() {
        assertThrows(CooperativaInvalidException.class, () -> registrar(serlogin, 0L, "x", "X"));
        assertThrows(CooperativaInvalidException.class, () -> registrar(serlogin, 20L, "  ", "X"));
        assertThrows(CooperativaInvalidException.class, () -> registrar(serlogin, 20L, "x", " "));
        assertEquals(3, servicio.list(serlogin, false).size());
    }

    @Test
    void registrar_con_un_org_id_que_ya_existe_da_conflicto() {
        assertThrows(CooperativaConflictException.class, () -> registrar(serlogin, CHONE, "otro", "Otro"));
    }

    @Test
    void registrar_con_un_slug_que_ya_existe_da_conflicto_sin_distinguir_mayusculas() {
        assertThrows(CooperativaConflictException.class, () -> registrar(serlogin, 20L, "chone", "Otra"));
        assertThrows(CooperativaConflictException.class, () -> registrar(serlogin, 20L, "CHONE", "Otra"));
    }

    // ── suspender, reactivar y dar de baja ─────────────────────────────

    @Test
    void suspender_y_reactivar_se_guardan() {
        assertEquals(Estado.SUSPENDIDA, servicio.suspend(serlogin, CHONE).getEstado());
        assertFalse(nombres(servicio.list(serlogin, false)).contains("Chone"));
        assertEquals(Estado.ACTIVA, servicio.reactivate(serlogin, CHONE).getEstado());
        assertTrue(nombres(servicio.list(serlogin, false)).contains("Chone"));
    }

    @Test
    void suspender_una_suspendida_o_reactivar_una_activa_lanza_error() {
        assertThrows(CooperativaInvalidException.class, () -> servicio.suspend(serlogin, SUSPENDIDA));
        assertThrows(CooperativaInvalidException.class, () -> servicio.reactivate(serlogin, CHONE));
    }

    @Test
    void dar_de_baja_la_saca_de_las_listas_y_libera_el_slug() {
        assertEquals(Estado.BAJA, servicio.darDeBaja(serlogin, CHONE).getEstado());

        assertFalse(nombres(servicio.list(serlogin, true)).contains("Chone"));
        assertThrows(CooperativaNotFoundException.class, () -> servicio.getById(serlogin, CHONE));
        assertEquals(30L, registrar(serlogin, 30L, "chone", "Chone Nueva").getOrgId());
    }

    @Test
    void una_cooperativa_dada_de_baja_ya_no_admite_cambios() {
        servicio.darDeBaja(serlogin, CHONE);

        assertThrows(CooperativaNotFoundException.class, () -> servicio.reactivate(serlogin, CHONE));
        assertThrows(CooperativaNotFoundException.class, () -> servicio.darDeBaja(serlogin, CHONE));
    }

    @Test
    void una_cooperativa_no_puede_cambiar_estados_ni_los_suyos() {
        assertThrows(ForbiddenException.class, () -> servicio.suspend(calceta, CALCETA));
        assertThrows(ForbiddenException.class, () -> servicio.reactivate(calceta, SUSPENDIDA));
        assertThrows(ForbiddenException.class, () -> servicio.darDeBaja(calceta, CALCETA));
        assertEquals(Estado.ACTIVA, servicio.getById(calceta, CALCETA).getEstado());
    }

    @Test
    void cambiar_el_estado_de_una_cooperativa_que_no_existe_da_no_encontrado() {
        assertThrows(CooperativaNotFoundException.class, () -> servicio.suspend(serlogin, 999L));
    }
}

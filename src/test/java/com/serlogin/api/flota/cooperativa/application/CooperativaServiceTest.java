package com.serlogin.api.flota.cooperativa.application;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa.Estado;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaNotFoundException;
import com.serlogin.api.flota.cooperativa.infrastructure.memory.InMemoryCooperativaRepository;
import com.serlogin.api.flota.shared.application.Contexto;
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

    @Test
    void serlogin_lista_las_cooperativas_activas_por_nombre() {
        assertEquals(List.of("15 de Abril", "Calceta", "Chone"), nombres(servicio.list(serlogin, false)));
    }

    @Test
    void listar_oculta_las_inactivas_salvo_que_se_pidan() {
        assertEquals(4, servicio.list(serlogin, true).size());
        assertTrue(nombres(servicio.list(serlogin, true)).contains("Coop Vieja"));
        assertTrue(!nombres(servicio.list(serlogin, false)).contains("Coop Vieja"));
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
}

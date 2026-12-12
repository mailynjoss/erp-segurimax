package com.serlogin.api.flota.shared.application;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import com.serlogin.api.flota.shared.domain.exceptions.ForbiddenException;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import org.junit.jupiter.api.Test;

class ContextoTest {

    @Test
    void una_cooperativa_crea_siempre_en_la_suya() {
        Contexto calceta = Contexto.cooperativa(5L);

        assertEquals(5L, calceta.orgObjetivo(null));
        assertEquals(5L, calceta.orgObjetivo(5L));
    }

    @Test
    void una_cooperativa_no_puede_crear_en_otra_el_valor_se_ignora() {
        assertEquals(5L, Contexto.cooperativa(5L).orgObjetivo(9L));
    }

    @Test
    void serlogin_crea_en_la_cooperativa_que_indica() {
        assertEquals(5L, Contexto.plataforma(3L).orgObjetivo(5L));
    }

    @Test
    void solo_serlogin_pasa_exigirPlataforma() {
        Contexto.plataforma(3L).exigirPlataforma("hacer algo");

        assertThrows(ForbiddenException.class, () -> Contexto.cooperativa(5L).exigirPlataforma("hacer algo"));
    }

    @Test
    void serlogin_no_es_una_cooperativa_y_sin_indicar_cual_lanza_error() {
        assertThrows(ValidationException.class, () -> Contexto.plataforma(3L).orgObjetivo(null));
    }
}

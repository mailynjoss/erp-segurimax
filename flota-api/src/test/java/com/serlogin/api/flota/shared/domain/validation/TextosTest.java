package com.serlogin.api.flota.shared.domain.validation;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

class TextosTest {

    @Test
    void null_y_vacio_dan_null() {
        assertNull(Textos.opcional(null));
        assertNull(Textos.opcional(""));
        assertNull(Textos.opcional("   "));
    }

    @Test
    void quita_los_espacios_de_los_extremos() {
        assertEquals("Matriz", Textos.opcional("  Matriz  "));
        assertEquals("Bahía", Textos.opcional("\t Bahía \n"));
    }

    @Test
    void quita_el_espacio_em_de_los_extremos() {
        assertEquals("Matriz", Textos.opcional(" Matriz "));
        assertNull(Textos.opcional(" "));
    }

    @Test
    void quita_el_espacio_duro_que_llega_al_pegar_desde_word_o_excel() {
        assertEquals("Matriz", Textos.opcional("Matriz "));
        assertEquals("Matriz", Textos.opcional(" Matriz "));
        assertNull(Textos.opcional(" "));
        assertNull(Textos.opcional("   "));
    }

    @Test
    void conserva_los_espacios_del_interior() {
        assertEquals("Agencia  Norte", Textos.opcional("Agencia  Norte"));
    }

    @Test
    void conserva_las_mayusculas_y_los_acentos() {
        assertEquals("Bahía de Caráquez", Textos.opcional(" Bahía de Caráquez "));
    }

    @Test
    void vacio_es_verdadero_para_null_vacios_y_espacios_de_cualquier_tipo() {
        assertTrue(Textos.vacio(null));
        assertTrue(Textos.vacio(""));
        assertTrue(Textos.vacio("   "));
        assertTrue(Textos.vacio(" "));
        assertTrue(Textos.vacio(" "));
    }

    @Test
    void vacio_es_falso_si_hay_texto() {
        assertFalse(Textos.vacio("a"));
        assertFalse(Textos.vacio(" a "));
    }
}

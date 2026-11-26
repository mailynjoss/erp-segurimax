package com.serlogin.api.flota.cooperativa.domain;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.cooperativa.domain.Cooperativa.Estado;
import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaInvalidException;
import org.junit.jupiter.api.Test;

class CooperativaTest {

    @Test
    void se_reconstruye_con_sus_datos_y_limpia_los_textos() {
        Cooperativa c = Cooperativa.rehydrate(10L, " calceta ", " Calceta ", Estado.ACTIVA);

        assertEquals(10L, c.getOrgId());
        assertEquals("calceta", c.getSlug());
        assertEquals("Calceta", c.getNombre());
        assertTrue(c.isActiva());
    }

    @Test
    void solo_la_activa_cuenta_como_activa() {
        assertFalse(Cooperativa.rehydrate(1L, "a", "A", Estado.SUSPENDIDA).isActiva());
        assertFalse(Cooperativa.rehydrate(1L, "a", "A", Estado.BAJA).isActiva());
    }

    @Test
    void los_datos_obligatorios_se_validan() {
        assertThrows(CooperativaInvalidException.class, () -> Cooperativa.rehydrate(0L, "a", "A", Estado.ACTIVA));
        assertThrows(CooperativaInvalidException.class, () -> Cooperativa.rehydrate(1L, " ", "A", Estado.ACTIVA));
        assertThrows(CooperativaInvalidException.class, () -> Cooperativa.rehydrate(1L, "a", null, Estado.ACTIVA));
        assertThrows(CooperativaInvalidException.class, () -> Cooperativa.rehydrate(1L, "a", "A", null));
    }

    @Test
    void registrar_crea_una_cooperativa_activa_con_el_id_de_central() {
        Cooperativa c = Cooperativa.registrar(15L, " chone ", " Chone ");

        assertEquals(15L, c.getOrgId());
        assertEquals("chone", c.getSlug());
        assertEquals("Chone", c.getNombre());
        assertEquals(Estado.ACTIVA, c.getEstado());
    }

    @Test
    void registrar_exige_los_datos() {
        assertThrows(CooperativaInvalidException.class, () -> Cooperativa.registrar(0L, "a", "A"));
        assertThrows(CooperativaInvalidException.class, () -> Cooperativa.registrar(1L, "  ", "A"));
        assertThrows(CooperativaInvalidException.class, () -> Cooperativa.registrar(1L, "a", null));
    }

    @Test
    void suspender_y_reactivar_cambian_el_estado_sin_tocar_el_original() {
        Cooperativa activa = Cooperativa.registrar(1L, "a", "A");

        Cooperativa suspendida = activa.suspender();
        Cooperativa otraVez = suspendida.reactivar();

        assertEquals(Estado.SUSPENDIDA, suspendida.getEstado());
        assertEquals(Estado.ACTIVA, otraVez.getEstado());
        assertEquals(Estado.ACTIVA, activa.getEstado());
        assertEquals(1L, suspendida.getOrgId());
        assertEquals("a", suspendida.getSlug());
    }

    @Test
    void suspender_una_suspendida_o_reactivar_una_activa_lanza_error() {
        Cooperativa activa = Cooperativa.registrar(1L, "a", "A");

        assertThrows(CooperativaInvalidException.class, activa::reactivar);
        assertThrows(CooperativaInvalidException.class, activa.suspender()::suspender);
    }

    @Test
    void darDeBaja_funciona_desde_activa_y_desde_suspendida() {
        Cooperativa activa = Cooperativa.registrar(1L, "a", "A");

        assertEquals(Estado.BAJA, activa.darDeBaja().getEstado());
        assertEquals(Estado.BAJA, activa.suspender().darDeBaja().getEstado());
        assertEquals(Estado.ACTIVA, activa.getEstado());
    }

    @Test
    void la_baja_es_definitiva_no_admite_ningun_cambio() {
        Cooperativa baja = Cooperativa.registrar(1L, "a", "A").darDeBaja();

        assertFalse(baja.isActiva());
        assertThrows(CooperativaInvalidException.class, baja::suspender);
        assertThrows(CooperativaInvalidException.class, baja::reactivar);
        assertThrows(CooperativaInvalidException.class, baja::darDeBaja);
    }

    @Test
    void el_estado_se_convierte_desde_el_texto_de_la_base() {
        assertEquals(Estado.ACTIVA, Estado.desdeCodigo("activa"));
        assertEquals(Estado.SUSPENDIDA, Estado.desdeCodigo("suspendida"));
        assertEquals(Estado.BAJA, Estado.desdeCodigo("baja"));
        assertThrows(CooperativaInvalidException.class, () -> Estado.desdeCodigo("otra"));
        assertThrows(CooperativaInvalidException.class, () -> Estado.desdeCodigo(null));
    }
}

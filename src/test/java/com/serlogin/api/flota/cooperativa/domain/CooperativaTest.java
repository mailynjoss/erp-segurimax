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
    void el_estado_se_convierte_desde_el_texto_de_la_base() {
        assertEquals(Estado.ACTIVA, Estado.desdeCodigo("activa"));
        assertEquals(Estado.SUSPENDIDA, Estado.desdeCodigo("suspendida"));
        assertEquals(Estado.BAJA, Estado.desdeCodigo("baja"));
        assertThrows(CooperativaInvalidException.class, () -> Estado.desdeCodigo("otra"));
        assertThrows(CooperativaInvalidException.class, () -> Estado.desdeCodigo(null));
    }
}

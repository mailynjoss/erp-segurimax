package com.serlogin.api.flota.agencia.domain;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaInvalidException;
import org.junit.jupiter.api.Test;

class AgenciaTest {

    private static Agencia matriz() {
        return Agencia.registrar(1L, "Matriz", "Av. 1 y Calle 2", "Manta", "Manabí", -0.9677, -80.7089);
    }

    // R1: el nombre es obligatorio y se limpia

    @Test
    void registrar_sin_nombre_lanza_error() {
        assertThrows(AgenciaInvalidException.class, () -> Agencia.registrar(1L, null, null, null, null, null, null));
    }

    @Test
    void registrar_con_nombre_en_blanco_lanza_error() {
        assertThrows(AgenciaInvalidException.class, () -> Agencia.registrar(1L, "   ", null, null, null, null, null));
        assertThrows(AgenciaInvalidException.class, () -> Agencia.registrar(1L, " ", null, null, null, null, null));
    }

    @Test
    void registrar_recorta_el_nombre_incluso_con_espacios_raros() {
        assertEquals("Matriz", Agencia.registrar(1L, "  Matriz ", null, null, null, null, null).getNombre());
        assertEquals("Matriz", Agencia.registrar(1L, " Matriz ", null, null, null, null, null).getNombre());
    }

    // R2: lo demás es opcional; en blanco queda vacío (null)

    @Test
    void los_textos_opcionales_en_blanco_quedan_en_null() {
        Agencia a = Agencia.registrar(1L, "Matriz", "  ", " ", "", null, null);

        assertNull(a.getDireccion());
        assertNull(a.getCiudad());
        assertNull(a.getProvincia());
    }

    @Test
    void los_textos_opcionales_se_recortan() {
        Agencia a = Agencia.registrar(1L, "Matriz", " Av. 1 ", " Manta ", " Manabí ", null, null);

        assertEquals("Av. 1", a.getDireccion());
        assertEquals("Manta", a.getCiudad());
        assertEquals("Manabí", a.getProvincia());
    }

    // R3: nace activa y sin id, en la cooperativa indicada

    @Test
    void registrar_crea_una_agencia_activa_sin_id() {
        Agencia a = matriz();

        assertNull(a.getAgenciaId());
        assertEquals(1L, a.getOrgId());
        assertTrue(a.isActivo());
    }

    // R4: las coordenadas van juntas y en rango

    @Test
    void una_sola_coordenada_lanza_error() {
        assertThrows(AgenciaInvalidException.class, () -> Agencia.registrar(1L, "Matriz", null, null, null, 10.0, null));
        assertThrows(AgenciaInvalidException.class, () -> Agencia.registrar(1L, "Matriz", null, null, null, null, 10.0));
    }

    @Test
    void sin_coordenadas_es_valido() {
        Agencia a = Agencia.registrar(1L, "Matriz", null, null, null, null, null);

        assertNull(a.getLat());
        assertNull(a.getLon());
    }

    @Test
    void los_limites_de_las_coordenadas_son_validos() {
        assertEquals(90.0, Agencia.registrar(1L, "N", null, null, null, 90.0, 180.0).getLat());
        assertEquals(-180.0, Agencia.registrar(1L, "S", null, null, null, -90.0, -180.0).getLon());
    }

    @Test
    void latitud_o_longitud_fuera_de_rango_lanza_error() {
        assertThrows(AgenciaInvalidException.class, () -> Agencia.registrar(1L, "A", null, null, null, 90.01, 0.0));
        assertThrows(AgenciaInvalidException.class, () -> Agencia.registrar(1L, "A", null, null, null, -90.01, 0.0));
        assertThrows(AgenciaInvalidException.class, () -> Agencia.registrar(1L, "A", null, null, null, 0.0, 180.01));
        assertThrows(AgenciaInvalidException.class, () -> Agencia.registrar(1L, "A", null, null, null, 0.0, -180.01));
    }

    @Test
    void coordenadas_que_no_son_numeros_lanzan_error() {
        assertThrows(AgenciaInvalidException.class,
                () -> Agencia.registrar(1L, "A", null, null, null, Double.NaN, 0.0));
        assertThrows(AgenciaInvalidException.class,
                () -> Agencia.registrar(1L, "A", null, null, null, 0.0, Double.POSITIVE_INFINITY));
    }

    // R5: ids válidos

    @Test
    void orgId_cero_o_negativo_lanza_error() {
        assertThrows(AgenciaInvalidException.class, () -> Agencia.registrar(0L, "Matriz", null, null, null, null, null));
        assertThrows(AgenciaInvalidException.class, () -> Agencia.registrar(-1L, "Matriz", null, null, null, null, null));
    }

    @Test
    void agenciaId_cero_o_negativo_lanza_error() {
        assertThrows(AgenciaInvalidException.class,
                () -> Agencia.rehydrate(0L, 1L, "Matriz", null, null, null, null, null, true));
        assertThrows(AgenciaInvalidException.class,
                () -> Agencia.rehydrate(-5L, 1L, "Matriz", null, null, null, null, null, true));
    }

    @Test
    void conId_asigna_el_id_y_conserva_lo_demas() {
        Agencia a = matriz().conId(7L);

        assertEquals(7L, a.getAgenciaId());
        assertEquals("Matriz", a.getNombre());
        assertEquals(1L, a.getOrgId());
        assertTrue(a.isActivo());
    }

    // R6: actualizar conserva la cooperativa y el estado, y no modifica el original

    @Test
    void actualizarDatos_cambia_los_datos_y_conserva_cooperativa_id_y_estado() {
        Agencia original = matriz().conId(7L).deactivate();

        Agencia nueva = original.actualizarDatos("Matriz Norte", null, "Portoviejo", "Manabí", null, null);

        assertEquals("Matriz Norte", nueva.getNombre());
        assertNull(nueva.getDireccion());
        assertEquals("Portoviejo", nueva.getCiudad());
        assertEquals(7L, nueva.getAgenciaId());
        assertEquals(1L, nueva.getOrgId());
        assertFalse(nueva.isActivo());
    }

    @Test
    void actualizarDatos_no_modifica_la_agencia_original() {
        Agencia original = matriz();

        Agencia nueva = original.actualizarDatos("Otra", null, null, null, null, null);

        assertNotSame(original, nueva);
        assertEquals("Matriz", original.getNombre());
        assertEquals("Manta", original.getCiudad());
    }

    @Test
    void actualizarDatos_valida_igual_que_al_registrar() {
        Agencia a = matriz();

        assertThrows(AgenciaInvalidException.class, () -> a.actualizarDatos("  ", null, null, null, null, null));
        assertThrows(AgenciaInvalidException.class, () -> a.actualizarDatos("X", null, null, null, 5.0, null));
    }

    // R7: activar y desactivar

    @Test
    void desactivar_y_activar_cambian_el_estado_sin_tocar_el_original() {
        Agencia activa = matriz();

        Agencia inactiva = activa.deactivate();
        Agencia otraVez = inactiva.activate();

        assertFalse(inactiva.isActivo());
        assertTrue(otraVez.isActivo());
        assertTrue(activa.isActivo());
    }

    @Test
    void desactivar_una_inactiva_lanza_error() {
        Agencia inactiva = matriz().deactivate();

        assertThrows(AgenciaInvalidException.class, inactiva::deactivate);
    }

    @Test
    void activar_una_activa_lanza_error() {
        assertThrows(AgenciaInvalidException.class, () -> matriz().activate());
    }
}

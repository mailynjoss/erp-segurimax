package com.serlogin.api.flota.agencia.infrastructure.persistence.jpa;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.agencia.domain.Agencia;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaConflictException;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaInvalidException;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaNotFoundException;
import com.serlogin.api.flota.shared.BaseLocalDisponible;
import com.serlogin.api.flota.shared.application.Contexto;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;

/**
 * Contra la base local de docker compose (rol serlogin_app, con seguridad por fila y la semilla sintética:
 * cooperativas 1 y 2, SERLOGIN 3). Levanta el contexto de Spring Boot sin servidor web. Si la base no está
 * disponible, las pruebas se omiten. Cada prueba usa nombres únicos; la base local es sintética y se reinicia con
 * "docker compose down -v". Otra base: variables DB_URL, DB_USER y DB_PASSWORD.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.NONE)
@ExtendWith(BaseLocalDisponible.class)
class AgenciaJpaAdapterTest {

    private static final Contexto COOP_1 = Contexto.cooperativa(1L);
    private static final Contexto COOP_2 = Contexto.cooperativa(2L);
    private static final Contexto SERLOGIN = Contexto.plataforma(3L);

    @Autowired
    private AgenciaJpaAdapter adapter;

    private static String nombreNuevo() {
        return "T" + UUID.randomUUID().toString().replace("-", "").substring(0, 10);
    }

    private Agencia nueva(Contexto contexto, String nombre) {
        return Agencia.registrar(contexto.orgId(), nombre, "Av. 1 y Calle 2", "Manta", "Manabí", -0.9677, -80.7089);
    }

    private static List<Long> ids(List<Agencia> lista) {
        return lista.stream().map(Agencia::getAgenciaId).toList();
    }

    // ── guardar y leer ─────────────────────────────────────────────────

    @Test
    void guarda_una_agencia_nueva_con_id_y_la_lee_igual() {
        Agencia guardada = adapter.save(COOP_1, nueva(COOP_1, nombreNuevo()));

        assertNotNull(guardada.getAgenciaId());
        Agencia leida = adapter.findById(COOP_1, guardada.getAgenciaId()).orElseThrow();
        assertEquals(guardada.getNombre(), leida.getNombre());
        assertEquals(1L, leida.getOrgId());
        assertTrue(leida.isActivo());
        assertEquals("Manta", leida.getCiudad());
        assertEquals(-0.9677, leida.getLat());
        assertEquals(-80.7089, leida.getLon());
    }

    @Test
    void guarda_sin_datos_opcionales_ni_coordenadas() {
        Agencia guardada = adapter.save(COOP_1, Agencia.registrar(1L, nombreNuevo(), null, null, null, null, null));

        Agencia leida = adapter.findById(COOP_1, guardada.getAgenciaId()).orElseThrow();
        assertNull(leida.getDireccion());
        assertNull(leida.getLat());
        assertNull(leida.getLon());
    }

    @Test
    void la_latitud_y_la_longitud_se_redondean_a_seis_decimales_como_la_base() {
        Agencia guardada = adapter.save(COOP_1,
                Agencia.registrar(1L, nombreNuevo(), null, null, null, -0.12345678, 10.9999996));

        Agencia leida = adapter.findById(COOP_1, guardada.getAgenciaId()).orElseThrow();
        assertEquals(-0.123457, leida.getLat());
        assertEquals(11.0, leida.getLon());
        assertEquals(leida.getLat(), guardada.getLat());
    }

    // ── aislamiento por cooperativa ────────────────────────────────────

    @Test
    void una_cooperativa_no_ve_las_agencias_de_otra() {
        long id = adapter.save(COOP_1, nueva(COOP_1, nombreNuevo())).getAgenciaId();

        assertTrue(adapter.findById(COOP_2, id).isEmpty());
        assertFalse(ids(adapter.findAll(COOP_2, 2L, true)).contains(id));
        assertTrue(adapter.findAll(COOP_2, 1L, true).isEmpty());
    }

    @Test
    void serlogin_ve_las_agencias_de_cualquier_cooperativa() {
        long id1 = adapter.save(COOP_1, nueva(COOP_1, nombreNuevo())).getAgenciaId();
        long id2 = adapter.save(COOP_2, nueva(COOP_2, nombreNuevo())).getAgenciaId();

        assertTrue(adapter.findById(SERLOGIN, id1).isPresent());
        assertTrue(adapter.findById(SERLOGIN, id2).isPresent());
        assertTrue(ids(adapter.findAll(SERLOGIN, 1L, false)).contains(id1));
        assertFalse(ids(adapter.findAll(SERLOGIN, 1L, false)).contains(id2));
        assertTrue(ids(adapter.findAll(SERLOGIN, 2L, false)).contains(id2));
    }

    @Test
    void una_cooperativa_no_puede_modificar_una_agencia_ajena() {
        Agencia ajena = adapter.save(COOP_1, nueva(COOP_1, nombreNuevo()));

        assertThrows(AgenciaNotFoundException.class,
                () -> adapter.save(COOP_2, ajena.actualizarDatos("Intrusa", null, null, null, null, null)));
        assertEquals(ajena.getNombre(), adapter.findById(COOP_1, ajena.getAgenciaId()).orElseThrow().getNombre());
    }

    @Test
    void una_organizacion_desconocida_no_ve_nada() {
        assertTrue(adapter.findAll(Contexto.cooperativa(999L), 999L, true).isEmpty());
    }

    // ── nombre único por cooperativa ───────────────────────────────────

    @Test
    void el_nombre_repetido_en_la_cooperativa_da_conflicto_y_en_otra_se_acepta() {
        String nombre = nombreNuevo();
        adapter.save(COOP_1, nueva(COOP_1, nombre));

        assertThrows(AgenciaConflictException.class, () -> adapter.save(COOP_1, nueva(COOP_1, nombre)));
        assertNotNull(adapter.save(COOP_2, nueva(COOP_2, nombre)).getAgenciaId());
    }

    @Test
    void renombrar_a_un_nombre_que_ya_existe_da_conflicto_y_no_cambia_nada() {
        String ocupado = nombreNuevo();
        adapter.save(COOP_1, nueva(COOP_1, ocupado));
        Agencia otra = adapter.save(COOP_1, nueva(COOP_1, nombreNuevo()));

        assertThrows(AgenciaConflictException.class,
                () -> adapter.save(COOP_1, otra.actualizarDatos(ocupado, null, null, null, null, null)));
        assertEquals(otra.getNombre(), adapter.findById(COOP_1, otra.getAgenciaId()).orElseThrow().getNombre());
    }

    // ── actualizar, activar y desactivar ───────────────────────────────

    @Test
    void actualiza_los_datos_y_el_estado_y_lo_persiste() {
        Agencia guardada = adapter.save(COOP_1, nueva(COOP_1, nombreNuevo()));
        String nuevoNombre = nombreNuevo();

        adapter.save(COOP_1, guardada.actualizarDatos(nuevoNombre, null, "Portoviejo", "Manabí", null, null).deactivate());

        Agencia leida = adapter.findById(COOP_1, guardada.getAgenciaId()).orElseThrow();
        assertEquals(nuevoNombre, leida.getNombre());
        assertEquals("Portoviejo", leida.getCiudad());
        assertNull(leida.getDireccion());
        assertNull(leida.getLat());
        assertFalse(leida.isActivo());
        assertEquals(1L, leida.getOrgId());
    }

    @Test
    void las_inactivas_solo_salen_si_se_piden() {
        Agencia guardada = adapter.save(COOP_1, nueva(COOP_1, nombreNuevo()));
        adapter.save(COOP_1, guardada.deactivate());

        assertFalse(ids(adapter.findAll(COOP_1, 1L, false)).contains(guardada.getAgenciaId()));
        assertTrue(ids(adapter.findAll(COOP_1, 1L, true)).contains(guardada.getAgenciaId()));
    }

    @Test
    void una_inactiva_sigue_reservando_su_nombre() {
        String nombre = nombreNuevo();
        Agencia guardada = adapter.save(COOP_1, nueva(COOP_1, nombre));
        adapter.save(COOP_1, guardada.deactivate());

        assertThrows(AgenciaConflictException.class, () -> adapter.save(COOP_1, nueva(COOP_1, nombre)));
    }

    // ── SERLOGIN crea en una cooperativa; solo en cooperativas ─────────

    @Test
    void serlogin_crea_una_agencia_en_la_cooperativa_que_indica() {
        Agencia guardada = adapter.save(SERLOGIN,
                Agencia.registrar(2L, nombreNuevo(), null, "Chone", null, null, null));

        assertEquals(2L, guardada.getOrgId());
        assertTrue(adapter.findById(COOP_2, guardada.getAgenciaId()).isPresent());
        assertTrue(adapter.findById(COOP_1, guardada.getAgenciaId()).isEmpty());
    }

    @Test
    void la_base_rechaza_una_agencia_de_serlogin_o_de_una_organizacion_que_no_es_cooperativa() {
        AgenciaInvalidException deSerlogin = assertThrows(AgenciaInvalidException.class,
                () -> adapter.save(SERLOGIN, Agencia.registrar(3L, nombreNuevo(), null, null, null, null, null)));
        assertTrue(deSerlogin.getMessage().contains("cooperativa cliente"), deSerlogin.getMessage());

        assertThrows(AgenciaInvalidException.class,
                () -> adapter.save(SERLOGIN, Agencia.registrar(999L, nombreNuevo(), null, null, null, null, null)));
    }
}

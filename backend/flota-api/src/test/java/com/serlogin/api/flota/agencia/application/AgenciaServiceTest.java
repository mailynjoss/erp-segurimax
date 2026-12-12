package com.serlogin.api.flota.agencia.application;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.agencia.application.in.command.RegisterAgenciaCommand;
import com.serlogin.api.flota.agencia.application.in.command.UpdateAgenciaCommand;
import com.serlogin.api.flota.agencia.domain.Agencia;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaConflictException;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaInvalidException;
import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaNotFoundException;
import com.serlogin.api.flota.agencia.infrastructure.memory.InMemoryAgenciaRepository;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import java.util.List;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class AgenciaServiceTest {

    private final Contexto coopA = Contexto.cooperativa(1L);
    private final Contexto coopB = Contexto.cooperativa(2L);
    private final Contexto serlogin = Contexto.plataforma(3L);

    private AgenciaService servicio;

    @BeforeEach
    void preparar() {
        servicio = new AgenciaService(new InMemoryAgenciaRepository());
    }

    private Agencia registrar(Contexto contexto, String nombre) {
        return registrarPara(contexto, null, nombre);
    }

    /** orgIdDestino solo lo respeta SERLOGIN; para una cooperativa se ignora. */
    private Agencia registrarPara(Contexto contexto, Long orgIdDestino, String nombre) {
        return servicio.register(new RegisterAgenciaCommand(contexto, orgIdDestino, nombre, "Av. 1 y Calle 2", "Manta",
                "Manabí", -0.9677, -80.7089));
    }

    private UpdateAgenciaCommand cambio(Contexto contexto, long id, String nombre) {
        return new UpdateAgenciaCommand(contexto, id, nombre, null, "Portoviejo", "Manabí", null, null);
    }

    // ── registrar ──────────────────────────────────────────────────────

    @Test
    void registrar_guarda_la_agencia_con_id_activa_y_en_la_cooperativa_del_contexto() {
        Agencia a = registrar(coopA, "Matriz");

        assertNotNull(a.getAgenciaId());
        assertEquals(1L, a.getOrgId());
        assertEquals("Matriz", a.getNombre());
        assertTrue(a.isActivo());
    }

    @Test
    void registrar_con_datos_invalidos_lanza_error_y_no_guarda_nada() {
        RegisterAgenciaCommand sinNombre = new RegisterAgenciaCommand(coopA, null, "  ", null, null, null, null, null);
        RegisterAgenciaCommand coordenadaSola = new RegisterAgenciaCommand(coopA, null, "Matriz", null, null, null, 5.0, null);

        assertThrows(AgenciaInvalidException.class, () -> servicio.register(sinNombre));
        assertThrows(AgenciaInvalidException.class, () -> servicio.register(coordenadaSola));
        assertTrue(servicio.list(coopA, null, true).isEmpty());
    }

    @Test
    void el_mismo_nombre_en_la_misma_cooperativa_da_conflicto() {
        registrar(coopA, "Matriz");

        assertThrows(AgenciaConflictException.class, () -> registrar(coopA, "Matriz"));
        assertThrows(AgenciaConflictException.class, () -> registrar(coopA, "  Matriz "));
    }

    @Test
    void el_mismo_nombre_en_otra_cooperativa_se_acepta() {
        registrar(coopA, "Matriz");

        assertEquals(2L, registrar(coopB, "Matriz").getOrgId());
    }

    @Test
    void una_agencia_inactiva_sigue_reservando_su_nombre() {
        long id = registrar(coopA, "Matriz").getAgenciaId();
        servicio.deactivate(coopA, id);

        assertThrows(AgenciaConflictException.class, () -> registrar(coopA, "Matriz"));
    }

    // ── SERLOGIN registra para sus cooperativas cliente ────────────────

    @Test
    void serlogin_registra_la_agencia_en_la_cooperativa_que_indica() {
        Agencia a = registrarPara(serlogin, 1L, "Matriz");

        assertEquals(1L, a.getOrgId());
        assertEquals("Matriz", servicio.getById(coopA, a.getAgenciaId()).getNombre());
        assertThrows(AgenciaNotFoundException.class, () -> servicio.getById(coopB, a.getAgenciaId()));
    }

    @Test
    void serlogin_sin_indicar_cooperativa_lanza_error_y_no_guarda_nada() {
        assertThrows(ValidationException.class, () -> registrarPara(serlogin, null, "Matriz"));
        assertTrue(servicio.list(coopA, null, true).isEmpty());
        assertTrue(servicio.list(serlogin, 3L, true).isEmpty());
    }

    @Test
    void una_cooperativa_no_puede_registrar_en_otra_el_destino_se_ignora() {
        Agencia a = registrarPara(coopA, 2L, "Matriz");

        assertEquals(1L, a.getOrgId());
        assertTrue(servicio.list(coopB, null, true).isEmpty());
    }

    @Test
    void serlogin_repite_el_nombre_en_cooperativas_distintas_pero_no_dentro_de_una() {
        registrarPara(serlogin, 1L, "Matriz");

        assertEquals(2L, registrarPara(serlogin, 2L, "Matriz").getOrgId());
        assertThrows(AgenciaConflictException.class, () -> registrarPara(serlogin, 1L, "Matriz"));
    }

    @Test
    void serlogin_con_una_cooperativa_invalida_lanza_error() {
        assertThrows(AgenciaInvalidException.class, () -> registrarPara(serlogin, 0L, "Matriz"));
        assertThrows(AgenciaInvalidException.class, () -> registrarPara(serlogin, -4L, "Matriz"));
    }

    @Test
    void serlogin_modifica_agencias_de_una_cooperativa_sin_cambiarle_la_cooperativa() {
        long id = registrarPara(serlogin, 1L, "Matriz").getAgenciaId();

        Agencia renombrada = servicio.update(cambio(serlogin, id, "Matriz Norte"));
        Agencia inactiva = servicio.deactivate(serlogin, id);

        assertEquals(1L, renombrada.getOrgId());
        assertEquals(1L, inactiva.getOrgId());
        assertFalse(servicio.getById(coopA, id).isActivo());
    }

    // ── consultar y listar ─────────────────────────────────────────────

    @Test
    void consultar_una_propia_funciona_y_una_ajena_o_inexistente_no_se_distinguen() {
        long id = registrar(coopA, "Matriz").getAgenciaId();

        assertEquals("Matriz", servicio.getById(coopA, id).getNombre());
        assertThrows(AgenciaNotFoundException.class, () -> servicio.getById(coopB, id));
        assertThrows(AgenciaNotFoundException.class, () -> servicio.getById(coopA, 999L));
    }

    @Test
    void serlogin_consulta_las_agencias_de_cualquier_cooperativa() {
        long id = registrar(coopA, "Matriz").getAgenciaId();

        assertEquals(1L, servicio.getById(serlogin, id).getOrgId());
    }

    @Test
    void listar_muestra_solo_las_de_la_cooperativa_por_id() {
        registrar(coopA, "Matriz");
        registrar(coopB, "Bahía");
        registrar(coopA, "Manta");

        List<Agencia> lista = servicio.list(coopA, null, false);

        assertEquals(List.of("Matriz", "Manta"), lista.stream().map(Agencia::getNombre).toList());
    }

    @Test
    void una_cooperativa_que_pide_las_de_otra_recibe_solo_las_suyas() {
        registrar(coopA, "Matriz");
        registrar(coopB, "Bahía");

        List<Agencia> lista = servicio.list(coopA, 2L, false);

        assertEquals(List.of("Matriz"), lista.stream().map(Agencia::getNombre).toList());
    }

    @Test
    void listar_oculta_las_inactivas_salvo_que_se_pidan() {
        registrar(coopA, "Matriz");
        long inactiva = registrar(coopA, "Manta").getAgenciaId();
        servicio.deactivate(coopA, inactiva);

        assertEquals(1, servicio.list(coopA, null, false).size());
        assertEquals(2, servicio.list(coopA, null, true).size());
    }

    @Test
    void serlogin_lista_las_agencias_de_la_cooperativa_que_indica() {
        registrar(coopA, "Matriz");
        registrar(coopA, "Manta");
        registrar(coopB, "Bahía");

        assertEquals(2, servicio.list(serlogin, 1L, false).size());
        assertEquals(List.of("Bahía"), servicio.list(serlogin, 2L, false).stream().map(Agencia::getNombre).toList());
        assertTrue(servicio.list(serlogin, 99L, false).isEmpty());
    }

    @Test
    void serlogin_sin_indicar_la_cooperativa_no_puede_listar() {
        registrar(coopA, "Matriz");

        assertThrows(ValidationException.class, () -> servicio.list(serlogin, null, false));
    }

    // ── actualizar ─────────────────────────────────────────────────────

    @Test
    void actualizar_cambia_los_datos_y_conserva_cooperativa_y_estado() {
        long id = registrar(coopA, "Matriz").getAgenciaId();
        servicio.deactivate(coopA, id);

        Agencia a = servicio.update(cambio(coopA, id, "Matriz Norte"));

        assertEquals("Matriz Norte", a.getNombre());
        assertEquals("Portoviejo", a.getCiudad());
        assertNull(a.getDireccion());
        assertEquals(1L, a.getOrgId());
        assertFalse(a.isActivo());
        assertEquals("Matriz Norte", servicio.getById(coopA, id).getNombre());
    }

    @Test
    void actualizar_una_agencia_ajena_o_inexistente_da_no_encontrado() {
        long id = registrar(coopA, "Matriz").getAgenciaId();

        assertThrows(AgenciaNotFoundException.class, () -> servicio.update(cambio(coopB, id, "Otra")));
        assertThrows(AgenciaNotFoundException.class, () -> servicio.update(cambio(coopA, 999L, "Otra")));
        assertEquals("Matriz", servicio.getById(coopA, id).getNombre());
    }

    @Test
    void renombrar_a_un_nombre_que_ya_existe_en_la_cooperativa_da_conflicto() {
        registrar(coopA, "Matriz");
        long id = registrar(coopA, "Manta").getAgenciaId();

        assertThrows(AgenciaConflictException.class, () -> servicio.update(cambio(coopA, id, "Matriz")));
        assertEquals("Manta", servicio.getById(coopA, id).getNombre());
    }

    @Test
    void actualizar_conservando_su_propio_nombre_no_da_conflicto() {
        long id = registrar(coopA, "Matriz").getAgenciaId();

        assertEquals("Portoviejo", servicio.update(cambio(coopA, id, "Matriz")).getCiudad());
    }

    @Test
    void actualizar_con_datos_invalidos_lanza_error_y_no_cambia_lo_guardado() {
        long id = registrar(coopA, "Matriz").getAgenciaId();

        assertThrows(AgenciaInvalidException.class, () -> servicio.update(cambio(coopA, id, "  ")));
        assertEquals("Manta", servicio.getById(coopA, id).getCiudad());
    }

    // ── activar y desactivar ───────────────────────────────────────────

    @Test
    void desactivar_y_activar_se_guardan() {
        long id = registrar(coopA, "Matriz").getAgenciaId();

        assertFalse(servicio.deactivate(coopA, id).isActivo());
        assertFalse(servicio.getById(coopA, id).isActivo());
        assertTrue(servicio.activate(coopA, id).isActivo());
        assertTrue(servicio.getById(coopA, id).isActivo());
    }

    @Test
    void desactivar_una_inactiva_o_activar_una_activa_lanza_error() {
        long id = registrar(coopA, "Matriz").getAgenciaId();

        assertThrows(AgenciaInvalidException.class, () -> servicio.activate(coopA, id));
        servicio.deactivate(coopA, id);
        assertThrows(AgenciaInvalidException.class, () -> servicio.deactivate(coopA, id));
    }

    @Test
    void activar_o_desactivar_una_agencia_ajena_da_no_encontrado() {
        long id = registrar(coopA, "Matriz").getAgenciaId();

        assertThrows(AgenciaNotFoundException.class, () -> servicio.deactivate(coopB, id));
        assertThrows(AgenciaNotFoundException.class, () -> servicio.activate(coopB, id));
        assertTrue(servicio.getById(coopA, id).isActivo());
    }
}

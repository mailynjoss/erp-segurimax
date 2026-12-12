package com.serlogin.api.flota.vehiculo.application;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import com.serlogin.api.flota.tipoVehiculo.application.TipoVehiculoService;
import com.serlogin.api.flota.tipoVehiculo.application.in.command.RegisterTipoVehiculoCommand;
import com.serlogin.api.flota.tipoVehiculo.domain.exceptions.TipoVehiculoNotFoundException;
import com.serlogin.api.flota.tipoVehiculo.infrastructure.memory.InMemoryTipoVehiculoRepository;
import com.serlogin.api.flota.vehiculo.application.in.command.RegisterVehiculoCommand;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoConflictException;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoInvalidException;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoNotFoundException;
import com.serlogin.api.flota.vehiculo.infrastructure.memory.InMemoryVehiculoRepository;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class VehiculoServiceTest {

    private static final Instant AHORA = Instant.parse("2026-11-24T12:00:00Z");

    private final Contexto coopA = Contexto.cooperativa(1L);
    private final Contexto coopB = Contexto.cooperativa(2L);
    private final Contexto serlogin = Contexto.plataforma(3L);

    private TipoVehiculoService tipos;
    private VehiculoService servicio;
    private long tipoMoto;

    @BeforeEach
    void preparar() {
        InMemoryTipoVehiculoRepository repoTipos = new InMemoryTipoVehiculoRepository();
        tipos = new TipoVehiculoService(repoTipos);
        servicio = new VehiculoService(new InMemoryVehiculoRepository(), repoTipos,
                Clock.fixed(AHORA, ZoneOffset.UTC));
        tipoMoto = tipos.register(new RegisterTipoVehiculoCommand("moto", "Motocicleta", "moto")).getTipoVehiculoId();
    }

    private RegisterVehiculoCommand comando(Contexto contexto, String placa) {
        return new RegisterVehiculoCommand(contexto, tipoMoto, placa, 18, "AZUL", "MarcaX", "XTZ 125", 2022, null, null, 125);
    }

    // ── registrar ──────────────────────────────────────────────────────

    @Test
    void registrar_guarda_el_vehiculo_con_id_en_la_cooperativa_del_contexto() {
        Vehiculo v = servicio.register(comando(coopA, "kc781d"));

        assertNotNull(v.getVehiculoId());
        assertEquals(1L, v.getOrgId());
        assertEquals("KC781D", v.getPlaca());
        assertEquals(EstadoVehiculo.OPERATIVO, v.getEstado());
        assertEquals("XTZ 125", v.getFicha().modelo());
    }

    @Test
    void registrar_con_tipo_inexistente_lanza_no_encontrado() {
        RegisterVehiculoCommand c = new RegisterVehiculoCommand(coopA, 999L, "KC781D", null, null, null, null, null, null, null, null);

        assertThrows(TipoVehiculoNotFoundException.class, () -> servicio.register(c));
    }

    @Test
    void registrar_con_tipo_inactivo_lanza_error() {
        tipos.deactivate(tipoMoto);

        assertThrows(VehiculoInvalidException.class, () -> servicio.register(comando(coopA, "KC781D")));
    }

    @Test
    void registrar_con_placa_repetida_en_la_misma_cooperativa_lanza_conflicto() {
        servicio.register(comando(coopA, "KC781D"));

        assertThrows(VehiculoConflictException.class, () -> servicio.register(comando(coopA, "kc781d")));
    }

    @Test
    void la_placa_es_unica_en_todo_el_sistema_aunque_sea_de_otra_cooperativa() {
        servicio.register(comando(coopA, "KC781D"));

        VehiculoConflictException e = assertThrows(VehiculoConflictException.class,
                () -> servicio.register(comando(coopB, "KC781D")));
        assertFalse(e.getMessage().toLowerCase().contains("cooperativa"), "no debe revelar dónde está la placa");
    }

    @Test
    void la_placa_de_un_vehiculo_de_baja_se_puede_reutilizar() {
        long id = servicio.register(comando(coopA, "KC781D")).getVehiculoId();
        servicio.darDeBaja(coopA, id);

        assertNotNull(servicio.register(comando(coopB, "KC781D")).getVehiculoId());
    }

    @Test
    void registrar_con_datos_invalidos_lanza_error_y_no_guarda() {
        RegisterVehiculoCommand c = new RegisterVehiculoCommand(coopA, tipoMoto, "KC781D", null, null, null, null, 1800, null, null, null);

        assertThrows(VehiculoInvalidException.class, () -> servicio.register(c));
        assertTrue(servicio.list(serlogin, true).isEmpty());
    }

    // ── aislamiento por cooperativa ────────────────────────────────────

    @Test
    void una_cooperativa_no_ve_los_vehiculos_de_otra() {
        long idA = servicio.register(comando(coopA, "AAA001")).getVehiculoId();
        servicio.register(comando(coopB, "BBB001"));

        assertEquals(1, servicio.list(coopA, false).size());
        assertEquals("AAA001", servicio.list(coopA, false).get(0).getPlaca());
        assertThrows(VehiculoNotFoundException.class, () -> servicio.getById(coopB, idA));
    }

    @Test
    void serlogin_ve_los_vehiculos_de_todas_las_cooperativas() {
        long idA = servicio.register(comando(coopA, "AAA001")).getVehiculoId();
        servicio.register(comando(coopB, "BBB001"));

        assertEquals(2, servicio.list(serlogin, false).size());
        assertEquals("AAA001", servicio.getById(serlogin, idA).getPlaca());
    }

    @Test
    void una_cooperativa_no_puede_modificar_un_vehiculo_ajeno() {
        long idA = servicio.register(comando(coopA, "AAA001")).getVehiculoId();

        assertThrows(VehiculoNotFoundException.class, () -> servicio.updateKm(coopB, idA, 500));
        assertThrows(VehiculoNotFoundException.class, () -> servicio.changeEstado(coopB, idA, EstadoVehiculo.TALLER));
        assertThrows(VehiculoNotFoundException.class, () -> servicio.darDeBaja(coopB, idA));
        assertEquals(0, servicio.getById(coopA, idA).getKmActuales());
    }

    // ── listar y consultar ─────────────────────────────────────────────

    @Test
    void listar_no_incluye_las_bajas_salvo_que_se_pidan() {
        servicio.register(comando(coopA, "AAA001"));
        long idBaja = servicio.register(comando(coopA, "AAA002")).getVehiculoId();
        servicio.darDeBaja(coopA, idBaja);

        assertEquals(1, servicio.list(coopA, false).size());
        assertEquals(2, servicio.list(coopA, true).size());
    }

    @Test
    void consultar_un_id_inexistente_lanza_no_encontrado() {
        assertThrows(VehiculoNotFoundException.class, () -> servicio.getById(coopA, 99L));
    }

    // ── kilometraje, estado y baja ─────────────────────────────────────

    @Test
    void actualizar_km_se_guarda_y_nunca_retrocede() {
        long id = servicio.register(comando(coopA, "AAA001")).getVehiculoId();

        assertEquals(1200, servicio.updateKm(coopA, id, 1200).getKmActuales());
        assertEquals(1200, servicio.getById(coopA, id).getKmActuales());
        assertThrows(VehiculoInvalidException.class, () -> servicio.updateKm(coopA, id, 1100));
        assertEquals(1200, servicio.getById(coopA, id).getKmActuales());
    }

    @Test
    void cambiar_estado_se_guarda() {
        long id = servicio.register(comando(coopA, "AAA001")).getVehiculoId();

        assertEquals(EstadoVehiculo.NO_OPERATIVA, servicio.changeEstado(coopA, id, EstadoVehiculo.NO_OPERATIVA).getEstado());
        assertEquals(EstadoVehiculo.NO_OPERATIVA, servicio.getById(coopA, id).getEstado());
    }

    @Test
    void dar_de_baja_guarda_la_fecha_del_reloj_y_ya_no_admite_cambios() {
        long id = servicio.register(comando(coopA, "AAA001")).getVehiculoId();

        Vehiculo baja = servicio.darDeBaja(coopA, id);

        assertEquals(EstadoVehiculo.BAJA, baja.getEstado());
        assertEquals(AHORA, baja.getDeletedAt());
        assertThrows(VehiculoInvalidException.class, () -> servicio.updateKm(coopA, id, 5000));
        assertThrows(VehiculoInvalidException.class, () -> servicio.darDeBaja(coopA, id));
    }
}

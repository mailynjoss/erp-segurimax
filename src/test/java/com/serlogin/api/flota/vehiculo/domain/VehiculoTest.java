package com.serlogin.api.flota.vehiculo.domain;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoInvalidException;
import java.time.Instant;
import org.junit.jupiter.api.Test;

class VehiculoTest {

    private static final Instant AHORA = Instant.parse("2026-11-24T12:00:00Z");

    private static Vehiculo moto() {
        return Vehiculo.registrar(1L, 1L, "AAA001", null, null);
    }

    // ── registrar ──────────────────────────────────────────────────────

    @Test
    void registrar_sin_placa_lanza_error() {
        assertThrows(VehiculoInvalidException.class, () -> Vehiculo.registrar(1L, 1L, " ", null, null));
        assertThrows(VehiculoInvalidException.class, () -> Vehiculo.registrar(1L, 1L, null, null, null));
    }

    @Test
    void registrar_con_placa_valida_inicia_operativo_con_km_cero_y_sin_id() {
        Vehiculo vehiculo = moto();

        assertEquals("AAA001", vehiculo.getPlaca());
        assertEquals(0, vehiculo.getKmActuales());
        assertEquals(EstadoVehiculo.OPERATIVO, vehiculo.getEstado());
        assertNull(vehiculo.getVehiculoId());
        assertNull(vehiculo.getDeletedAt());
        assertNull(vehiculo.getAnio());
        assertNull(vehiculo.getCilindraje());
    }

    @Test
    void registrar_normaliza_la_placa_sin_espacios_y_en_mayusculas() {
        assertEquals("KC781D", Vehiculo.registrar(1L, 1L, "  kc781d ", null, null).getPlaca());
    }

    @Test
    void registrar_exige_cooperativa_y_tipo_validos() {
        assertThrows(VehiculoInvalidException.class, () -> Vehiculo.registrar(0L, 1L, "AAA001", null, null));
        assertThrows(VehiculoInvalidException.class, () -> Vehiculo.registrar(1L, 0L, "AAA001", null, null));
    }

    @Test
    void registrar_con_anio_fuera_de_1900_a_2100_lanza_error() {
        assertThrows(VehiculoInvalidException.class, () -> Vehiculo.registrar(1L, 1L, "AAA001", 1899, null));
        assertThrows(VehiculoInvalidException.class, () -> Vehiculo.registrar(1L, 1L, "AAA001", 2101, null));
    }

    @Test
    void registrar_con_anio_en_los_limites_es_valido() {
        assertEquals(1900, Vehiculo.registrar(1L, 1L, "AAA001", 1900, null).getAnio());
        assertEquals(2100, Vehiculo.registrar(1L, 1L, "AAA001", 2100, null).getAnio());
    }

    @Test
    void registrar_con_cilindraje_cero_o_negativo_lanza_error() {
        assertThrows(VehiculoInvalidException.class, () -> Vehiculo.registrar(1L, 1L, "AAA001", null, 0));
        assertThrows(VehiculoInvalidException.class, () -> Vehiculo.registrar(1L, 1L, "AAA001", null, -5));
    }

    @Test
    void registrar_con_anio_y_cilindraje_validos_los_conserva() {
        Vehiculo vehiculo = Vehiculo.registrar(1L, 1L, "AAA001", 2020, 1600);

        assertEquals(2020, vehiculo.getAnio());
        assertEquals(1600, vehiculo.getCilindraje());
    }

    @Test
    void la_ficha_conserva_los_datos_y_limpia_los_textos_en_blanco() {
        Vehiculo vehiculo = Vehiculo.registrar(1L, 1L, "AAA001",
                new Vehiculo.Ficha(18, " AZUL ", "  ", "XTZ 125", 2022, "CH123", null, 125));

        assertEquals(18, vehiculo.getNumeroUnidad());
        assertEquals("AZUL", vehiculo.getFicha().color());
        assertNull(vehiculo.getFicha().marca());
        assertEquals("XTZ 125", vehiculo.getFicha().modelo());
        assertEquals("CH123", vehiculo.getFicha().chasis());
        assertNull(vehiculo.getFicha().motor());
    }

    // ── kilometraje (regla 1) ──────────────────────────────────────────

    @Test
    void actualizar_km_sube_el_kilometraje_y_no_modifica_el_original() {
        Vehiculo original = moto();
        Vehiculo actualizado = original.actualizarKm(1500);

        assertEquals(1500, actualizado.getKmActuales());
        assertEquals(0, original.getKmActuales());
        assertNotSame(original, actualizado);
    }

    @Test
    void actualizar_km_al_mismo_valor_es_valido() {
        assertEquals(1500, moto().actualizarKm(1500).actualizarKm(1500).getKmActuales());
    }

    @Test
    void actualizar_km_nunca_retrocede() {
        Vehiculo vehiculo = moto().actualizarKm(1500);

        assertThrows(VehiculoInvalidException.class, () -> vehiculo.actualizarKm(1499));
    }

    @Test
    void actualizar_km_negativo_lanza_error() {
        assertThrows(VehiculoInvalidException.class, () -> moto().actualizarKm(-1));
    }

    // ── estados ────────────────────────────────────────────────────────

    @Test
    void cambia_a_no_operativa_y_vuelve_a_operativo() {
        Vehiculo noOperativa = moto().cambiarEstado(EstadoVehiculo.NO_OPERATIVA);
        assertEquals(EstadoVehiculo.NO_OPERATIVA, noOperativa.getEstado());

        assertEquals(EstadoVehiculo.OPERATIVO, noOperativa.cambiarEstado(EstadoVehiculo.OPERATIVO).getEstado());
    }

    @Test
    void cambia_a_taller() {
        assertEquals(EstadoVehiculo.TALLER, moto().cambiarEstado(EstadoVehiculo.TALLER).getEstado());
    }

    @Test
    void cambiar_al_mismo_estado_lanza_error() {
        assertThrows(VehiculoInvalidException.class, () -> moto().cambiarEstado(EstadoVehiculo.OPERATIVO));
    }

    @Test
    void la_baja_no_se_hace_cambiando_el_estado() {
        assertThrows(VehiculoInvalidException.class, () -> moto().cambiarEstado(EstadoVehiculo.BAJA));
    }

    @Test
    void cambiar_a_estado_nulo_lanza_error() {
        assertThrows(VehiculoInvalidException.class, () -> moto().cambiarEstado(null));
    }

    // ── baja (regla 3) ─────────────────────────────────────────────────

    @Test
    void dar_de_baja_marca_el_estado_y_la_fecha() {
        Vehiculo baja = moto().darDeBaja(AHORA);

        assertEquals(EstadoVehiculo.BAJA, baja.getEstado());
        assertEquals(AHORA, baja.getDeletedAt());
        assertTrue(baja.estaDeBaja());
        assertFalse(moto().estaDeBaja());
    }

    @Test
    void dar_de_baja_sin_fecha_lanza_error() {
        assertThrows(VehiculoInvalidException.class, () -> moto().darDeBaja(null));
    }

    @Test
    void un_vehiculo_de_baja_no_admite_cambios() {
        Vehiculo baja = moto().darDeBaja(AHORA);

        assertThrows(VehiculoInvalidException.class, () -> baja.darDeBaja(AHORA));
        assertThrows(VehiculoInvalidException.class, () -> baja.actualizarKm(10));
        assertThrows(VehiculoInvalidException.class, () -> baja.cambiarEstado(EstadoVehiculo.OPERATIVO));
    }

    @Test
    void baja_si_y_solo_si_hay_fecha_de_baja() {
        assertThrows(VehiculoInvalidException.class, () -> Vehiculo.rehydrate(1L, 1L, 1L, "AAA001",
                Vehiculo.Ficha.vacia(), 0, EstadoVehiculo.BAJA, null));
        assertThrows(VehiculoInvalidException.class, () -> Vehiculo.rehydrate(1L, 1L, 1L, "AAA001",
                Vehiculo.Ficha.vacia(), 0, EstadoVehiculo.OPERATIVO, AHORA));
    }

    // ── reconstrucción desde la base ───────────────────────────────────

    @Test
    void rehydrate_reconstruye_un_vehiculo_guardado() {
        Vehiculo v = Vehiculo.rehydrate(7L, 2L, 3L, "BBB002", Vehiculo.Ficha.vacia(), 900,
                EstadoVehiculo.NO_OPERATIVA, null);

        assertEquals(7L, v.getVehiculoId());
        assertEquals(2L, v.getOrgId());
        assertEquals(900, v.getKmActuales());
        assertEquals(EstadoVehiculo.NO_OPERATIVA, v.getEstado());
    }

    @Test
    void rehydrate_con_id_invalido_lanza_error() {
        assertThrows(VehiculoInvalidException.class, () -> Vehiculo.rehydrate(0L, 1L, 1L, "AAA001",
                Vehiculo.Ficha.vacia(), 0, EstadoVehiculo.OPERATIVO, null));
    }
}

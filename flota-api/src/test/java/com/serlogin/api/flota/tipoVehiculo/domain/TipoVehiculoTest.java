package com.serlogin.api.flota.tipoVehiculo.domain;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.CategoriaVehiculo;
import com.serlogin.api.flota.tipoVehiculo.domain.exceptions.TipoVehiculoInvalidException;
import org.junit.jupiter.api.Test;

class TipoVehiculoTest {

    private static TipoVehiculo moto() {
        return TipoVehiculo.create("moto", "Motocicleta", CategoriaVehiculo.MOTO);
    }

    // R1: el código es obligatorio

    @Test
    void crear_sin_codigo_lanza_error() {
        assertThrows(TipoVehiculoInvalidException.class,
            () -> TipoVehiculo.create(null, "Motocicleta", CategoriaVehiculo.MOTO));
    }

    @Test
    void crear_con_codigo_en_blanco_lanza_error() {
        assertThrows(TipoVehiculoInvalidException.class,
            () -> TipoVehiculo.create("   ", "Motocicleta", CategoriaVehiculo.MOTO));
    }

    // R2: el código se normaliza (sin espacios en los extremos y en minúscula, como el catálogo de la base)

    @Test
    void crear_normaliza_codigo_a_minusculas_sin_espacios() {
        assertEquals("moto", TipoVehiculo.create("  MoTo ", "Motocicleta", CategoriaVehiculo.MOTO).getCodigo());
    }

    // R3: el nombre es obligatorio

    @Test
    void crear_sin_nombre_lanza_error() {
        assertThrows(TipoVehiculoInvalidException.class,
            () -> TipoVehiculo.create("moto", null, CategoriaVehiculo.MOTO));
        assertThrows(TipoVehiculoInvalidException.class,
            () -> TipoVehiculo.create("moto", " ", CategoriaVehiculo.MOTO));
    }

    @Test
    void crear_recorta_el_nombre() {
        assertEquals("Motocicleta", TipoVehiculo.create("moto", "  Motocicleta ", CategoriaVehiculo.MOTO).getNombre());
    }

    // R4: la categoría es obligatoria

    @Test
    void crear_sin_categoria_lanza_error() {
        assertThrows(TipoVehiculoInvalidException.class, () -> TipoVehiculo.create("moto", "Motocicleta", null));
    }

    // R6: un tipo nuevo nace activo y sin id

    @Test
    void crear_con_datos_validos_nace_activo_y_sin_id() {
        TipoVehiculo tipo = moto();

        assertTrue(tipo.isActive());
        assertNull(tipo.getTipoVehiculoId());
        assertEquals(CategoriaVehiculo.MOTO, tipo.getCategoria());
    }

    @Test
    void un_id_cero_o_negativo_lanza_error() {
        assertThrows(TipoVehiculoInvalidException.class,
            () -> TipoVehiculo.rehydrate(0L, "moto", "Motocicleta", CategoriaVehiculo.MOTO, true));
        assertThrows(TipoVehiculoInvalidException.class,
            () -> TipoVehiculo.rehydrate(-3L, "moto", "Motocicleta", CategoriaVehiculo.MOTO, true));
    }

    // R7: se desactiva y se vuelve a activar; hacerlo sin que corresponda es un error

    @Test
    void desactivar_marca_inactivo_y_no_modifica_el_original() {
        TipoVehiculo original = moto();
        TipoVehiculo inactivo = original.deactivate();

        assertFalse(inactivo.isActive());
        assertTrue(original.isActive());
        assertNotSame(original, inactivo);
    }

    @Test
    void activar_marca_activo() {
        assertTrue(moto().deactivate().activate().isActive());
    }

    @Test
    void desactivar_un_tipo_ya_inactivo_lanza_error() {
        TipoVehiculo inactivo = moto().deactivate();

        assertThrows(TipoVehiculoInvalidException.class, inactivo::deactivate);
    }

    @Test
    void activar_un_tipo_ya_activo_lanza_error() {
        assertThrows(TipoVehiculoInvalidException.class, () -> moto().activate());
    }

    @Test
    void rehydrate_conserva_los_datos_y_el_id() {
        TipoVehiculo tipo = TipoVehiculo.rehydrate(5L, "camion", "Camión", CategoriaVehiculo.CAMION, false);

        assertEquals(5L, tipo.getTipoVehiculoId());
        assertEquals("camion", tipo.getCodigo());
        assertFalse(tipo.isActive());
    }
}

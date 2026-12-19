package com.serlogin.api.acceso.infrastructure.web;

import org.junit.jupiter.api.Test;

import java.util.Optional;

import static org.junit.jupiter.api.Assertions.assertEquals;

class ReglasDePermisoTest {

    private final ReglasDePermiso reglas = ReglasDePermiso.fase1();

    @Test
    void cada_ruta_pide_el_permiso_de_su_accion() {
        assertEquals(Optional.of("flota.vehiculos:leer"), reglas.permisoPara("GET", "/api/flota/vehiculo/7"));
        assertEquals(Optional.of("flota.vehiculos:crear"), reglas.permisoPara("POST", "/api/flota/vehiculo"));
        assertEquals(Optional.of("flota.vehiculos:eliminar"), reglas.permisoPara("POST", "/api/flota/vehiculo/7/baja"));
        assertEquals(Optional.of("inventario.compras:aprobar"), reglas.permisoPara("POST", "/api/inventario/compras/3/anular"));
        assertEquals(Optional.of("inventario.compras:crear"), reglas.permisoPara("POST", "/api/inventario/compras/3/ingresos"));
        assertEquals(Optional.of("inventario.ordenes:aprobar"), reglas.permisoPara("POST", "/api/ordenes/5/anular"));
        assertEquals(Optional.of("inventario.ordenes:actualizar"), reglas.permisoPara("POST", "/api/ordenes/5/cerrar"));
        assertEquals(Optional.of("inventario.ordenes:crear"), reglas.permisoPara("POST", "/api/ordenes"));
    }

    @Test
    void una_ruta_sin_regla_no_tiene_permiso_definido() {
        assertEquals(Optional.empty(), reglas.permisoPara("GET", "/api/algo-nuevo"));
        assertEquals(Optional.empty(), reglas.permisoPara("DELETE", "/api/flota/vehiculo/7"));
    }
}

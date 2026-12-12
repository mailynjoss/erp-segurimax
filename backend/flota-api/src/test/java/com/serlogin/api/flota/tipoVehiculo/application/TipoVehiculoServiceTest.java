package com.serlogin.api.flota.tipoVehiculo.application;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.tipoVehiculo.application.in.command.RegisterTipoVehiculoCommand;
import com.serlogin.api.flota.tipoVehiculo.domain.TipoVehiculo;
import com.serlogin.api.flota.tipoVehiculo.domain.exceptions.TipoVehiculoConflictException;
import com.serlogin.api.flota.tipoVehiculo.domain.exceptions.TipoVehiculoNotFoundException;
import com.serlogin.api.flota.tipoVehiculo.infrastructure.memory.InMemoryTipoVehiculoRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class TipoVehiculoServiceTest {

    private TipoVehiculoService servicio;

    @BeforeEach
    void preparar() {
        servicio = new TipoVehiculoService(new InMemoryTipoVehiculoRepository());
    }

    private TipoVehiculo registrarMoto() {
        return servicio.register(new RegisterTipoVehiculoCommand("moto", "Motocicleta", "moto"));
    }

    @Test
    void registrar_guarda_el_tipo_con_id_y_activo() {
        TipoVehiculo tipo = registrarMoto();

        assertNotNull(tipo.getTipoVehiculoId());
        assertTrue(tipo.isActive());
        assertEquals("moto", tipo.getCodigo());
    }

    // R8: el código es único

    @Test
    void registrar_con_codigo_repetido_lanza_error() {
        registrarMoto();

        assertThrows(TipoVehiculoConflictException.class,
            () -> servicio.register(new RegisterTipoVehiculoCommand("moto", "Otra moto", "moto")));
    }

    @Test
    void el_codigo_repetido_se_detecta_aunque_cambien_mayusculas_y_espacios() {
        registrarMoto();

        assertThrows(TipoVehiculoConflictException.class,
            () -> servicio.register(new RegisterTipoVehiculoCommand("  MOTO ", "Otra moto", "moto")));
    }

    @Test
    void registrar_con_categoria_desconocida_lanza_error() {
        assertThrows(IllegalArgumentException.class,
            () -> servicio.register(new RegisterTipoVehiculoCommand("tractor", "Tractor", "tractor")));
    }

    @Test
    void consultar_un_id_inexistente_lanza_no_encontrado() {
        assertThrows(TipoVehiculoNotFoundException.class, () -> servicio.getById(99L));
    }

    @Test
    void listar_devuelve_todos_los_tipos() {
        registrarMoto();
        servicio.register(new RegisterTipoVehiculoCommand("auto", "Automóvil", "auto"));

        assertEquals(2, servicio.findAll().size());
    }

    @Test
    void desactivar_y_activar_persisten_el_cambio() {
        long id = registrarMoto().getTipoVehiculoId();

        assertFalse(servicio.deactivate(id).isActive());
        assertFalse(servicio.getById(id).isActive());
        assertTrue(servicio.activate(id).isActive());
    }
}

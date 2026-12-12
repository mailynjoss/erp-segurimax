package com.serlogin.api.flota.tipoVehiculo.infrastructure.web;

import static org.hamcrest.Matchers.hasSize;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.serlogin.api.flota.shared.infrastructure.web.GlobalExceptionHandler;
import com.serlogin.api.flota.tipoVehiculo.application.TipoVehiculoService;
import com.serlogin.api.flota.tipoVehiculo.application.in.command.RegisterTipoVehiculoCommand;
import com.serlogin.api.flota.tipoVehiculo.infrastructure.memory.InMemoryTipoVehiculoRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

/** El controlador con el caso de uso real y el repositorio en memoria; sin levantar Spring Boot. */
class TipoVehiculoControllerTest {

    private static final String RUTA = "/api/flota/tipo-vehiculo";

    private MockMvc mvc;
    private long idMoto;

    @BeforeEach
    void preparar() {
        TipoVehiculoService servicio = new TipoVehiculoService(new InMemoryTipoVehiculoRepository());
        idMoto = servicio.register(new RegisterTipoVehiculoCommand("moto", "Motocicleta", "moto")).getTipoVehiculoId();
        servicio.register(new RegisterTipoVehiculoCommand("camion", "Camión", "camion"));
        mvc = MockMvcBuilders.standaloneSetup(new TipoVehiculoController(servicio))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    @Test
    void listar_devuelve_el_catalogo() throws Exception {
        mvc.perform(get(RUTA))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", hasSize(2)))
                .andExpect(jsonPath("$[0].codigo").value("moto"));
    }

    @Test
    void consultar_devuelve_el_tipo_con_la_categoria_en_minuscula() throws Exception {
        mvc.perform(get(RUTA + "/" + idMoto))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.id").value(idMoto))
                .andExpect(jsonPath("$.nombre").value("Motocicleta"))
                .andExpect(jsonPath("$.categoria").value("moto"))
                .andExpect(jsonPath("$.activo").value(true));
    }

    @Test
    void consultar_un_id_inexistente_devuelve_404() throws Exception {
        mvc.perform(get(RUTA + "/9999"))
                .andExpect(status().isNotFound());
    }
}

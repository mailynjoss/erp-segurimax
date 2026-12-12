package com.serlogin.api.flota.vehiculo.infrastructure.web;

import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.not;
import static org.hamcrest.Matchers.hasSize;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.serlogin.api.flota.shared.infrastructure.security.ContextoNoAutenticadoResolver;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoSimuladoResolver;
import com.serlogin.api.flota.shared.infrastructure.web.GlobalExceptionHandler;
import com.serlogin.api.flota.tipoVehiculo.application.TipoVehiculoService;
import com.serlogin.api.flota.tipoVehiculo.application.in.command.RegisterTipoVehiculoCommand;
import com.serlogin.api.flota.tipoVehiculo.infrastructure.memory.InMemoryTipoVehiculoRepository;
import com.serlogin.api.flota.vehiculo.application.VehiculoService;
import com.serlogin.api.flota.vehiculo.infrastructure.memory.InMemoryVehiculoRepository;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

/** El controlador con los casos de uso reales y los repositorios en memoria; sin levantar Spring Boot. */
class VehiculoControllerTest {

    private static final String RUTA = "/api/flota/vehiculo";

    private MockMvc mvc;
    private long tipoMoto;

    @BeforeEach
    void preparar() {
        InMemoryTipoVehiculoRepository tipos = new InMemoryTipoVehiculoRepository();
        tipoMoto = new TipoVehiculoService(tipos)
                .register(new RegisterTipoVehiculoCommand("moto", "Motocicleta", "moto")).getTipoVehiculoId();
        VehiculoService servicio = new VehiculoService(new InMemoryVehiculoRepository(), tipos,
                Clock.fixed(Instant.parse("2026-11-24T12:00:00Z"), ZoneOffset.UTC));
        mvc = MockMvcBuilders.standaloneSetup(new VehiculoController(servicio, new ContextoSimuladoResolver()))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    private ResultActions registrar(String org, String placa) throws Exception {
        return mvc.perform(post(RUTA).header("X-Org-Id", org).contentType(MediaType.APPLICATION_JSON)
                .content("{\"tipoVehiculoId\":" + tipoMoto + ",\"placa\":\"" + placa + "\",\"marca\":\"MarcaX\","
                        + "\"modelo\":\"XTZ 125\",\"anio\":2022,\"cilindraje\":125,\"numeroUnidad\":18}"));
    }

    private long idDe(ResultActions respuesta) throws Exception {
        String cuerpo = respuesta.andReturn().getResponse().getContentAsString();
        return Long.parseLong(cuerpo.replaceAll(".*\"id\":(\\d+).*", "$1"));
    }

    // ── registrar ──────────────────────────────────────────────────────

    @Test
    void registrar_devuelve_201_con_la_cooperativa_de_la_autenticacion_y_el_estado_en_minuscula() throws Exception {
        registrar("1", "kc781d")
                .andExpect(status().isCreated())
                .andExpect(header().string("Location", containsString(RUTA + "/")))
                .andExpect(jsonPath("$.placa").value("KC781D"))
                .andExpect(jsonPath("$.orgId").value(1))
                .andExpect(jsonPath("$.estado").value("operativo"))
                .andExpect(jsonPath("$.kmActuales").value(0))
                .andExpect(jsonPath("$.modelo").value("XTZ 125"));
    }

    @Test
    void la_cooperativa_del_cuerpo_se_ignora() throws Exception {
        mvc.perform(post(RUTA).header("X-Org-Id", "1").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"tipoVehiculoId\":" + tipoMoto + ",\"placa\":\"AAA001\",\"orgId\":2}"))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.orgId").value(1));
    }

    @Test
    void la_respuesta_no_trae_datos_de_gps() throws Exception {
        registrar("1", "AAA001")
                .andExpect(jsonPath("$.gpsLat").doesNotExist())
                .andExpect(jsonPath("$.traccarDeviceId").doesNotExist());
    }

    @Test
    void registrar_sin_placa_devuelve_400_y_dice_cual_campo() throws Exception {
        mvc.perform(post(RUTA).header("X-Org-Id", "1").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"tipoVehiculoId\":" + tipoMoto + "}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.detail").value(containsString("placa")));
    }

    @Test
    void registrar_con_anio_invalido_devuelve_400() throws Exception {
        mvc.perform(post(RUTA).header("X-Org-Id", "1").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"tipoVehiculoId\":" + tipoMoto + ",\"placa\":\"AAA001\",\"anio\":1800}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.detail").value(containsString("año")));
    }

    @Test
    void registrar_con_tipo_inexistente_devuelve_404() throws Exception {
        mvc.perform(post(RUTA).header("X-Org-Id", "1").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"tipoVehiculoId\":999,\"placa\":\"AAA001\"}"))
                .andExpect(status().isNotFound());
    }

    @Test
    void registrar_una_placa_repetida_en_otra_cooperativa_devuelve_409_sin_revelar_donde() throws Exception {
        registrar("1", "KC781D").andExpect(status().isCreated());

        registrar("2", "KC781D")
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.detail").value(not(containsString("cooperativa"))));
    }

    // ── identificación ─────────────────────────────────────────────────

    @Test
    void sin_cabecera_de_cooperativa_devuelve_401() throws Exception {
        mvc.perform(get(RUTA)).andExpect(status().isUnauthorized());
    }

    @Test
    void con_cabeceras_invalidas_devuelve_401() throws Exception {
        mvc.perform(get(RUTA).header("X-Org-Id", "abc")).andExpect(status().isUnauthorized());
        mvc.perform(get(RUTA).header("X-Org-Id", "-3")).andExpect(status().isUnauthorized());
    }

    @Test
    void por_defecto_sin_autenticacion_configurada_todo_devuelve_401() throws Exception {
        MockMvc cerrado = MockMvcBuilders.standaloneSetup(
                        new VehiculoController(null, new ContextoNoAutenticadoResolver()))
                .setControllerAdvice(new GlobalExceptionHandler()).build();

        cerrado.perform(get(RUTA).header("X-Org-Id", "1")).andExpect(status().isUnauthorized());
    }

    // ── consultar y listar ─────────────────────────────────────────────

    @Test
    void consultar_un_vehiculo_propio_devuelve_200_y_uno_ajeno_404() throws Exception {
        long id = idDe(registrar("1", "AAA001"));

        mvc.perform(get(RUTA + "/" + id).header("X-Org-Id", "1"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.placa").value("AAA001"));
        mvc.perform(get(RUTA + "/" + id).header("X-Org-Id", "2")).andExpect(status().isNotFound());
        mvc.perform(get(RUTA + "/" + id).header("X-Org-Id", "3").header("X-Plataforma", "true"))
                .andExpect(status().isOk());
    }

    @Test
    void listar_muestra_solo_los_de_la_cooperativa_y_oculta_las_bajas() throws Exception {
        registrar("1", "AAA001");
        long baja = idDe(registrar("1", "AAA002"));
        registrar("2", "BBB001");
        mvc.perform(post(RUTA + "/" + baja + "/baja").header("X-Org-Id", "1")).andExpect(status().isOk());

        mvc.perform(get(RUTA).header("X-Org-Id", "1")).andExpect(jsonPath("$", hasSize(1)));
        mvc.perform(get(RUTA).param("incluirBajas", "true").header("X-Org-Id", "1"))
                .andExpect(jsonPath("$", hasSize(2)));
        mvc.perform(get(RUTA).header("X-Org-Id", "3").header("X-Plataforma", "true"))
                .andExpect(jsonPath("$", hasSize(2)));
    }

    // ── kilometraje, estado y baja ─────────────────────────────────────

    @Test
    void actualizar_km_sube_y_no_deja_bajar() throws Exception {
        long id = idDe(registrar("1", "AAA001"));

        mvc.perform(patch(RUTA + "/" + id + "/km").header("X-Org-Id", "1")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"km\":1200}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.kmActuales").value(1200));
        mvc.perform(patch(RUTA + "/" + id + "/km").header("X-Org-Id", "1")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"km\":1100}"))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.detail").value(containsString("no puede bajar")));
    }

    @Test
    void actualizar_km_de_un_vehiculo_ajeno_devuelve_404() throws Exception {
        long id = idDe(registrar("1", "AAA001"));

        mvc.perform(patch(RUTA + "/" + id + "/km").header("X-Org-Id", "2")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"km\":500}"))
                .andExpect(status().isNotFound());
    }

    @Test
    void cambiar_el_estado_acepta_los_del_ddl_y_rechaza_los_desconocidos_y_la_baja() throws Exception {
        long id = idDe(registrar("1", "AAA001"));

        mvc.perform(patch(RUTA + "/" + id + "/estado").header("X-Org-Id", "1")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"estado\":\"no_operativa\"}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.estado").value("no_operativa"));
        mvc.perform(patch(RUTA + "/" + id + "/estado").header("X-Org-Id", "1")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"estado\":\"perdida\"}"))
                .andExpect(status().isBadRequest());
        mvc.perform(patch(RUTA + "/" + id + "/estado").header("X-Org-Id", "1")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"estado\":\"baja\"}"))
                .andExpect(status().isBadRequest());
    }

    @Test
    void dar_de_baja_marca_la_fecha_y_despues_no_admite_cambios() throws Exception {
        long id = idDe(registrar("1", "AAA001"));

        mvc.perform(post(RUTA + "/" + id + "/baja").header("X-Org-Id", "1"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.estado").value("baja"))
                .andExpect(jsonPath("$.fechaBaja").value("2026-11-24T12:00:00Z"));
        mvc.perform(patch(RUTA + "/" + id + "/km").header("X-Org-Id", "1")
                        .contentType(MediaType.APPLICATION_JSON).content("{\"km\":10}"))
                .andExpect(status().isBadRequest());
    }
}

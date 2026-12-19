package com.serlogin.api.flota.trasladoVehiculo.infrastructure.web;

import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.hasSize;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.serlogin.api.flota.shared.infrastructure.security.ContextoNoAutenticadoResolver;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoSimuladoResolver;
import com.serlogin.api.flota.shared.infrastructure.web.GlobalExceptionHandler;
import com.serlogin.api.flota.trasladoVehiculo.application.TrasladoVehiculoService;
import com.serlogin.api.flota.trasladoVehiculo.infrastructure.memory.InMemoryTrasladoVehiculoRepository;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

/** El controlador con el caso de uso real y el repositorio en memoria; sin levantar Spring Boot. */
class TrasladoVehiculoControllerTest {

    private static final String RUTA = "/api/flota/traslado";

    private MockMvc mvc;

    // La moto 10 es de la cooperativa 1, con 5200 km. SERLOGIN es la organización 3 (plataforma).
    @BeforeEach
    void preparar() {
        InMemoryTrasladoVehiculoRepository repositorio = new InMemoryTrasladoVehiculoRepository();
        repositorio.registrarVehiculo(10L, 1L, 5200);
        Clock reloj = Clock.fixed(Instant.parse("2026-12-01T15:00:00Z"), ZoneOffset.UTC);
        mvc = MockMvcBuilders.standaloneSetup(new TrasladoVehiculoController(
                        new TrasladoVehiculoService(repositorio, reloj), new ContextoSimuladoResolver()))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    private static MockHttpServletRequestBuilder como(MockHttpServletRequestBuilder peticion, String org) {
        peticion = peticion.header("X-Org-Id", org);
        return "3".equals(org) ? peticion.header("X-Plataforma", "true") : peticion;
    }

    private ResultActions trasladar(String org, String cuerpo) throws Exception {
        return mvc.perform(como(post(RUTA), org).contentType(MediaType.APPLICATION_JSON).content(cuerpo));
    }

    private long idDe(ResultActions respuesta) throws Exception {
        String cuerpo = respuesta.andReturn().getResponse().getContentAsString();
        return Long.parseLong(cuerpo.replaceAll(".*\"id\":(\\d+).*", "$1"));
    }

    private static String cuerpo(String vehiculoId, String destinoId, String fecha, String motivo) {
        return "{\"vehiculoId\":" + vehiculoId + ",\"cooperativaDestinoId\":" + destinoId
                + (fecha == null ? "" : ",\"fechaEfectiva\":\"" + fecha + "\"")
                + (motivo == null ? "" : ",\"motivo\":\"" + motivo + "\"") + "}";
    }

    // ── trasladar ──────────────────────────────────────────────────────
    @Test
    void serlogin_traslada_y_responde_201_con_el_tramite() throws Exception {
        trasladar("3", cuerpo("10", "2", "2026-11-26", "Reasignación"))
                .andExpect(status().isCreated())
                .andExpect(header().string("Location", containsString(RUTA + "/")))
                .andExpect(jsonPath("$.vehiculoId").value(10))
                .andExpect(jsonPath("$.cooperativaOrigenId").value(1))
                .andExpect(jsonPath("$.cooperativaDestinoId").value(2))
                .andExpect(jsonPath("$.fechaEfectiva").value("2026-11-26"))
                .andExpect(jsonPath("$.kmAlTraslado").value(5200))
                .andExpect(jsonPath("$.motivo").value("Reasignación"))
                .andExpect(jsonPath("$.estado").value("ejecutado"));
    }

    @Test
    void sin_fecha_el_traslado_es_de_hoy() throws Exception {
        trasladar("3", cuerpo("10", "2", null, "Reasignación"))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.fechaEfectiva").value("2026-12-01"));
    }

    @Test
    void una_cooperativa_no_traslada_ni_siendo_la_duena_de_la_moto() throws Exception {
        trasladar("1", cuerpo("10", "2", null, "Reasignación")).andExpect(status().isForbidden());
    }

    @Test
    void sin_motivo_es_400() throws Exception {
        trasladar("3", cuerpo("10", "2", null, null)).andExpect(status().isBadRequest());
    }

    @Test
    void con_una_fecha_futura_es_400() throws Exception {
        trasladar("3", cuerpo("10", "2", "2026-12-02", "Reasignación")).andExpect(status().isBadRequest());
    }

    @Test
    void sin_vehiculo_o_sin_destino_es_400_y_no_un_error_del_servidor() throws Exception {
        trasladar("3", "{\"cooperativaDestinoId\":2,\"motivo\":\"Reasignación\"}").andExpect(status().isBadRequest());
        trasladar("3", "{\"vehiculoId\":10,\"motivo\":\"Reasignación\"}").andExpect(status().isBadRequest());
    }

    @Test
    void trasladar_a_la_cooperativa_que_ya_la_tiene_es_400() throws Exception {
        trasladar("3", cuerpo("10", "1", null, "Reasignación")).andExpect(status().isBadRequest());
    }

    @Test
    void sin_autenticar_es_401() throws Exception {
        MockMvc sinSesion = MockMvcBuilders.standaloneSetup(new TrasladoVehiculoController(
                        new TrasladoVehiculoService(new InMemoryTrasladoVehiculoRepository(), Clock.systemUTC()),
                        new ContextoNoAutenticadoResolver()))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();

        sinSesion.perform(post(RUTA).contentType(MediaType.APPLICATION_JSON)
                .content(cuerpo("10", "2", null, "Reasignación"))).andExpect(status().isUnauthorized());
    }

    // ── consultar ──────────────────────────────────────────────────────
    @Test
    void lo_ven_las_dos_cooperativas_y_serlogin() throws Exception {
        long id = idDe(trasladar("3", cuerpo("10", "2", null, "Reasignación")));

        for (String org : new String[] {"1", "2", "3"}) {
            mvc.perform(como(get(RUTA + "/" + id), org))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.id").value(id));
        }
    }

    @Test
    void una_cooperativa_ajena_recibe_404_igual_que_si_no_existiera() throws Exception {
        long id = idDe(trasladar("3", cuerpo("10", "2", null, "Reasignación")));

        mvc.perform(como(get(RUTA + "/" + id), "4")).andExpect(status().isNotFound());
        mvc.perform(como(get(RUTA + "/999"), "3")).andExpect(status().isNotFound());
    }

    @Test
    void lista_los_traslados_de_la_moto_el_mas_reciente_primero() throws Exception {
        trasladar("3", cuerpo("10", "2", "2026-11-10", "A la 2")).andExpect(status().isCreated());
        trasladar("3", cuerpo("10", "1", "2026-11-25", "De vuelta")).andExpect(status().isCreated());

        mvc.perform(como(get(RUTA).param("vehiculoId", "10"), "3"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", hasSize(2)))
                .andExpect(jsonPath("$[0].motivo").value("De vuelta"))
                .andExpect(jsonPath("$[1].motivo").value("A la 2"));
    }

    @Test
    void listar_sin_indicar_la_moto_es_400() throws Exception {
        mvc.perform(como(get(RUTA), "3")).andExpect(status().isBadRequest());
    }

    @Test
    void un_traslado_no_se_edita_ni_se_borra() throws Exception {
        long id = idDe(trasladar("3", cuerpo("10", "2", null, "Reasignación")));

        mvc.perform(como(put(RUTA + "/" + id), "3").contentType(MediaType.APPLICATION_JSON).content("{}"))
                .andExpect(status().isMethodNotAllowed());
        mvc.perform(como(delete(RUTA + "/" + id), "3")).andExpect(status().isMethodNotAllowed());
    }
}

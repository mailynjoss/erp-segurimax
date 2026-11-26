package com.serlogin.api.flota.agencia.infrastructure.web;

import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.hasSize;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.serlogin.api.flota.agencia.application.AgenciaService;
import com.serlogin.api.flota.agencia.infrastructure.memory.InMemoryAgenciaRepository;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoNoAutenticadoResolver;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoSimuladoResolver;
import com.serlogin.api.flota.shared.infrastructure.web.GlobalExceptionHandler;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

/** El controlador con el caso de uso real y el repositorio en memoria; sin levantar Spring Boot. */
class AgenciaControllerTest {

    private static final String RUTA = "/api/flota/agencia";

    private MockMvc mvc;

    @BeforeEach
    void preparar() {
        mvc = MockMvcBuilders.standaloneSetup(new AgenciaController(
                        new AgenciaService(new InMemoryAgenciaRepository()), new ContextoSimuladoResolver()))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    /** Una cooperativa (org) o SERLOGIN (org 3, plataforma). */
    private static MockHttpServletRequestBuilder como(MockHttpServletRequestBuilder peticion, String org) {
        peticion = peticion.header("X-Org-Id", org);
        return "3".equals(org) ? peticion.header("X-Plataforma", "true") : peticion;
    }

    private ResultActions registrar(String org, String cuerpo) throws Exception {
        return mvc.perform(como(post(RUTA), org).contentType(MediaType.APPLICATION_JSON).content(cuerpo));
    }

    private long idDe(ResultActions respuesta) throws Exception {
        String cuerpo = respuesta.andReturn().getResponse().getContentAsString();
        return Long.parseLong(cuerpo.replaceAll(".*\"id\":(\\d+).*", "$1"));
    }

    private static String agencia(String nombre) {
        return "{\"nombre\":\"" + nombre + "\",\"direccion\":\"Av. 1\",\"ciudad\":\"Manta\",\"provincia\":\"Manabí\","
                + "\"lat\":-0.9677,\"lon\":-80.7089}";
    }

    // ── registrar ──────────────────────────────────────────────────────

    @Test
    void una_cooperativa_registra_en_la_suya_y_el_destino_del_cuerpo_se_ignora() throws Exception {
        registrar("10", "{\"cooperativaId\":99,\"nombre\":\"Matriz\"}")
                .andExpect(status().isCreated())
                .andExpect(header().string("Location", containsString(RUTA + "/")))
                .andExpect(jsonPath("$.cooperativaId").value(10))
                .andExpect(jsonPath("$.nombre").value("Matriz"))
                .andExpect(jsonPath("$.activo").value(true));
    }

    @Test
    void serlogin_registra_en_la_cooperativa_que_indica() throws Exception {
        registrar("3", "{\"cooperativaId\":11,\"nombre\":\"Matriz\"}")
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.cooperativaId").value(11));
    }

    @Test
    void serlogin_sin_indicar_la_cooperativa_recibe_400() throws Exception {
        registrar("3", "{\"nombre\":\"Matriz\"}")
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.detail").value(containsString("cooperativa")));
    }

    @Test
    void registrar_con_datos_invalidos_da_400_y_con_nombre_repetido_409() throws Exception {
        registrar("10", "{\"nombre\":\"  \"}").andExpect(status().isBadRequest());
        registrar("10", "{\"nombre\":\"X\",\"lat\":5.0}").andExpect(status().isBadRequest());
        registrar("10", "{\"nombre\":\"X\",\"lat\":95.0,\"lon\":0.0}").andExpect(status().isBadRequest());

        registrar("10", agencia("Matriz")).andExpect(status().isCreated());
        registrar("10", agencia("Matriz")).andExpect(status().isConflict());
        registrar("11", agencia("Matriz")).andExpect(status().isCreated());
    }

    // ── consultar y listar ─────────────────────────────────────────────

    @Test
    void consultar_una_agencia_propia_200_y_una_ajena_404() throws Exception {
        long id = idDe(registrar("10", agencia("Matriz")));

        mvc.perform(como(get(RUTA + "/" + id), "10"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.ciudad").value("Manta"));
        mvc.perform(como(get(RUTA + "/" + id), "11")).andExpect(status().isNotFound());
        mvc.perform(como(get(RUTA + "/" + id), "3")).andExpect(status().isOk());
    }

    @Test
    void una_cooperativa_lista_solo_las_suyas() throws Exception {
        registrar("10", agencia("Matriz"));
        registrar("11", agencia("Bahía"));

        mvc.perform(como(get(RUTA), "10"))
                .andExpect(jsonPath("$", hasSize(1)))
                .andExpect(jsonPath("$[0].nombre").value("Matriz"));
        mvc.perform(como(get(RUTA).param("cooperativaId", "11"), "10"))
                .andExpect(jsonPath("$", hasSize(1)))
                .andExpect(jsonPath("$[0].nombre").value("Matriz"));
    }

    @Test
    void serlogin_lista_las_de_la_cooperativa_que_indica_y_sin_indicarla_400() throws Exception {
        registrar("10", agencia("Matriz"));
        registrar("11", agencia("Bahía"));
        registrar("11", agencia("Manta"));

        mvc.perform(como(get(RUTA).param("cooperativaId", "11"), "3"))
                .andExpect(status().isOk()).andExpect(jsonPath("$", hasSize(2)));
        mvc.perform(como(get(RUTA), "3")).andExpect(status().isBadRequest());
    }

    @Test
    void listar_oculta_las_inactivas_salvo_que_se_pidan() throws Exception {
        registrar("10", agencia("Matriz"));
        long manta = idDe(registrar("10", agencia("Manta")));
        mvc.perform(como(post(RUTA + "/" + manta + "/desactivar"), "10")).andExpect(status().isOk());

        mvc.perform(como(get(RUTA), "10")).andExpect(jsonPath("$", hasSize(1)));
        mvc.perform(como(get(RUTA).param("incluirInactivas", "true"), "10")).andExpect(jsonPath("$", hasSize(2)));
    }

    // ── actualizar, activar y desactivar ───────────────────────────────

    @Test
    void actualizar_reemplaza_los_datos_y_conserva_la_cooperativa() throws Exception {
        long id = idDe(registrar("10", agencia("Matriz")));

        mvc.perform(como(put(RUTA + "/" + id), "10").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"cooperativaId\":99,\"nombre\":\"Matriz Norte\",\"ciudad\":\"Portoviejo\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.nombre").value("Matriz Norte"))
                .andExpect(jsonPath("$.ciudad").value("Portoviejo"))
                .andExpect(jsonPath("$.direccion").doesNotExist())
                .andExpect(jsonPath("$.cooperativaId").value(10));
    }

    @Test
    void actualizar_una_ajena_404_y_con_un_nombre_que_ya_existe_409() throws Exception {
        long matriz = idDe(registrar("10", agencia("Matriz")));
        long manta = idDe(registrar("10", agencia("Manta")));

        mvc.perform(como(put(RUTA + "/" + matriz), "11").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"nombre\":\"Otra\"}"))
                .andExpect(status().isNotFound());
        mvc.perform(como(put(RUTA + "/" + manta), "10").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"nombre\":\"Matriz\"}"))
                .andExpect(status().isConflict());
    }

    @Test
    void serlogin_actualiza_y_desactiva_agencias_de_una_cooperativa() throws Exception {
        long id = idDe(registrar("3", "{\"cooperativaId\":11,\"nombre\":\"Matriz\"}"));

        mvc.perform(como(put(RUTA + "/" + id), "3").contentType(MediaType.APPLICATION_JSON)
                        .content("{\"nombre\":\"Matriz Nueva\"}"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.cooperativaId").value(11));
        mvc.perform(como(post(RUTA + "/" + id + "/desactivar"), "3"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.activo").value(false));
    }

    @Test
    void activar_y_desactivar_cambian_el_estado_y_repetirlo_da_400() throws Exception {
        long id = idDe(registrar("10", agencia("Matriz")));

        mvc.perform(como(post(RUTA + "/" + id + "/activar"), "10")).andExpect(status().isBadRequest());
        mvc.perform(como(post(RUTA + "/" + id + "/desactivar"), "10"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.activo").value(false));
        mvc.perform(como(post(RUTA + "/" + id + "/desactivar"), "10")).andExpect(status().isBadRequest());
        mvc.perform(como(post(RUTA + "/" + id + "/activar"), "10"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.activo").value(true));
    }

    @Test
    void una_agencia_no_se_borra_no_hay_delete() throws Exception {
        mvc.perform(como(delete(RUTA + "/1"), "10")).andExpect(status().isMethodNotAllowed());
    }

    @Test
    void sin_identificacion_devuelve_401() throws Exception {
        mvc.perform(get(RUTA)).andExpect(status().isUnauthorized());

        MockMvc cerrado = MockMvcBuilders.standaloneSetup(
                        new AgenciaController(null, new ContextoNoAutenticadoResolver()))
                .setControllerAdvice(new GlobalExceptionHandler()).build();
        cerrado.perform(get(RUTA).header("X-Org-Id", "10")).andExpect(status().isUnauthorized());
    }
}

package com.serlogin.api.flota.cooperativa.infrastructure.web;

import static org.hamcrest.Matchers.hasSize;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import com.serlogin.api.flota.cooperativa.application.CooperativaService;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa;
import com.serlogin.api.flota.cooperativa.domain.Cooperativa.Estado;
import com.serlogin.api.flota.cooperativa.infrastructure.memory.InMemoryCooperativaRepository;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoNoAutenticadoResolver;
import com.serlogin.api.flota.shared.infrastructure.security.ContextoSimuladoResolver;
import com.serlogin.api.flota.shared.infrastructure.web.GlobalExceptionHandler;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

/** El controlador con el caso de uso real y el repositorio en memoria; sin levantar Spring Boot. */
class CooperativaControllerTest {

    private static final String RUTA = "/api/flota/cooperativa";

    private MockMvc mvc;

    @BeforeEach
    void preparar() {
        InMemoryCooperativaRepository repo = new InMemoryCooperativaRepository();
        repo.agregar(Cooperativa.rehydrate(10L, "calceta", "Calceta", Estado.ACTIVA));
        repo.agregar(Cooperativa.rehydrate(11L, "chone", "Chone", Estado.ACTIVA));
        repo.agregar(Cooperativa.rehydrate(12L, "15-de-abril", "15 de Abril", Estado.ACTIVA));
        repo.agregar(Cooperativa.rehydrate(13L, "vieja", "Coop Vieja", Estado.SUSPENDIDA));
        mvc = MockMvcBuilders.standaloneSetup(new CooperativaController(new CooperativaService(repo),
                        new ContextoSimuladoResolver()))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    @Test
    void serlogin_lista_las_cooperativas_activas_por_nombre() throws Exception {
        mvc.perform(get(RUTA).header("X-Org-Id", "3").header("X-Plataforma", "true"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", hasSize(3)))
                .andExpect(jsonPath("$[0].nombre").value("15 de Abril"))
                .andExpect(jsonPath("$[1].nombre").value("Calceta"))
                .andExpect(jsonPath("$[2].nombre").value("Chone"))
                .andExpect(jsonPath("$[1].id").value(10))
                .andExpect(jsonPath("$[1].estado").value("activa"))
                .andExpect(jsonPath("$[1].activa").value(true));
    }

    @Test
    void incluirInactivas_muestra_tambien_las_suspendidas() throws Exception {
        mvc.perform(get(RUTA).param("incluirInactivas", "true").header("X-Org-Id", "3").header("X-Plataforma", "true"))
                .andExpect(jsonPath("$", hasSize(4)));
    }

    @Test
    void una_cooperativa_solo_se_ve_a_si_misma() throws Exception {
        mvc.perform(get(RUTA).header("X-Org-Id", "10"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$", hasSize(1)))
                .andExpect(jsonPath("$[0].nombre").value("Calceta"));
    }

    @Test
    void consultar_una_cooperativa_segun_quien_pregunta() throws Exception {
        mvc.perform(get(RUTA + "/11").header("X-Org-Id", "3").header("X-Plataforma", "true"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.slug").value("chone"));
        mvc.perform(get(RUTA + "/10").header("X-Org-Id", "10"))
                .andExpect(status().isOk()).andExpect(jsonPath("$.nombre").value("Calceta"));
        mvc.perform(get(RUTA + "/11").header("X-Org-Id", "10")).andExpect(status().isNotFound());
        mvc.perform(get(RUTA + "/999").header("X-Org-Id", "3").header("X-Plataforma", "true"))
                .andExpect(status().isNotFound());
    }

    @Test
    void es_de_solo_lectura_no_hay_escritura() throws Exception {
        mvc.perform(post(RUTA).header("X-Org-Id", "3").header("X-Plataforma", "true"))
                .andExpect(status().isMethodNotAllowed());
    }

    @Test
    void sin_identificacion_devuelve_401() throws Exception {
        mvc.perform(get(RUTA)).andExpect(status().isUnauthorized());

        MockMvc cerrado = MockMvcBuilders.standaloneSetup(
                        new CooperativaController(null, new ContextoNoAutenticadoResolver()))
                .setControllerAdvice(new GlobalExceptionHandler()).build();
        cerrado.perform(get(RUTA).header("X-Org-Id", "10")).andExpect(status().isUnauthorized());
    }
}

package com.serlogin.api.flota.trasladoVehiculo.infrastructure.persistence.jpa;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.shared.BaseLocalDisponible;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.trasladoVehiculo.EstadoTraslado;
import com.serlogin.api.flota.shared.infrastructure.jpa.ContextoJpa;
import com.serlogin.api.flota.trasladoVehiculo.domain.TrasladoVehiculo;
import com.serlogin.api.flota.trasladoVehiculo.domain.exceptions.TrasladoVehiculoInvalidException;
import jakarta.persistence.EntityManager;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Contra la base local de docker compose (rol serlogin_app, con seguridad por fila y la semilla sintética:
 * cooperativas 1 y 2, SERLOGIN 3). Levanta el contexto de Spring Boot sin servidor web. Si la base no está
 * disponible, las pruebas se omiten. Cada prueba crea su propia moto con una placa única, así que no choca con
 * las demás; la base local es sintética y se reinicia con "docker compose down -v".
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.NONE)
@ExtendWith(BaseLocalDisponible.class)
class TrasladoVehiculoJpaAdapterTest {

    private static final Contexto COOP_1 = Contexto.cooperativa(1L);
    private static final Contexto COOP_2 = Contexto.cooperativa(2L);
    private static final Contexto SERLOGIN = Contexto.plataforma(3L);

    @Autowired
    private TrasladoVehiculoJpaAdapter adapter;
    @Autowired
    private EntityManager entityManager;
    @Autowired
    private PlatformTransactionManager transacciones;

    /** Da de alta una moto nueva de la cooperativa 1 (con 800 km) y devuelve su id. */
    private long motoDeLaCooperativa1() {
        String placa = UUID.randomUUID().toString().replace("-", "").substring(0, 7).toUpperCase();
        Number id = new TransactionTemplate(transacciones).execute(estado -> {
            ContextoJpa.declarar(entityManager, SERLOGIN);
            return (Number) entityManager.createNativeQuery(
                            "INSERT INTO flota.vehiculo(org_id, tipo_vehiculo_id, placa, km_actuales) "
                                    + "VALUES (1, (SELECT min(tipo_vehiculo_id) FROM flota.tipo_vehiculo), ?1, 800) "
                                    + "RETURNING vehiculo_id")
                    .setParameter(1, placa)
                    .getSingleResult();
        });
        return id.longValue();
    }

    private static LocalDate haceDias(int dias) {
        return LocalDate.now().minusDays(dias);
    }

    // ── trasladar ──────────────────────────────────────────────────────
    @Test
    void traslada_la_moto_y_devuelve_el_tramite_con_origen_destino_y_km() {
        long moto = motoDeLaCooperativa1();

        TrasladoVehiculo t = adapter.trasladar(SERLOGIN, moto, 2L, haceDias(2), "Reasignación a la cooperativa 2");

        assertNotNull(t.getTrasladoId());
        assertEquals(moto, t.getVehiculoId());
        assertEquals(1L, t.getOrgOrigenId());
        assertEquals(2L, t.getOrgDestinoId());
        assertEquals(800, t.getKmAlTraslado());
        assertEquals(haceDias(2), t.getFechaEfectiva());
        assertEquals("Reasignación a la cooperativa 2", t.getMotivo());
        assertEquals(EstadoTraslado.EJECUTADO, t.getEstado());
    }

    @Test
    void trasladar_una_moto_que_no_existe_lanza_invalid_con_el_mensaje_de_la_base() {
        TrasladoVehiculoInvalidException e = assertThrows(TrasladoVehiculoInvalidException.class,
                () -> adapter.trasladar(SERLOGIN, 999_999_999L, 2L, haceDias(1), "Reasignación"));

        assertTrue(e.getMessage().contains("no existe"));
    }

    @Test
    void trasladar_a_la_cooperativa_que_ya_la_tiene_lanza_invalid() {
        long moto = motoDeLaCooperativa1();

        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> adapter.trasladar(SERLOGIN, moto, 1L, haceDias(1), "Reasignación"));
    }

    @Test
    void una_cooperativa_no_puede_trasladar_aunque_la_moto_sea_suya() {
        long moto = motoDeLaCooperativa1();

        assertThrows(TrasladoVehiculoInvalidException.class,
                () -> adapter.trasladar(COOP_1, moto, 2L, haceDias(1), "Reasignación"));
    }

    // ── leer ───────────────────────────────────────────────────────────
    @Test
    void lo_leen_las_dos_cooperativas_y_serlogin_pero_no_una_ajena() {
        long moto = motoDeLaCooperativa1();
        long id = adapter.trasladar(SERLOGIN, moto, 2L, haceDias(1), "Reasignación").getTrasladoId();

        assertTrue(adapter.findById(COOP_1, id).isPresent());
        assertTrue(adapter.findById(COOP_2, id).isPresent());
        assertTrue(adapter.findById(SERLOGIN, id).isPresent());
        assertTrue(adapter.findById(Contexto.cooperativa(99L), id).isEmpty());
    }

    @Test
    void lista_los_traslados_de_la_moto_el_mas_reciente_primero() {
        long moto = motoDeLaCooperativa1();
        long primero = adapter.trasladar(SERLOGIN, moto, 2L, haceDias(3), "A la 2").getTrasladoId();
        long segundo = adapter.trasladar(SERLOGIN, moto, 1L, haceDias(1), "De vuelta").getTrasladoId();

        List<TrasladoVehiculo> lista = adapter.findByVehiculo(SERLOGIN, moto);

        assertEquals(List.of(segundo, primero), lista.stream().map(TrasladoVehiculo::getTrasladoId).toList());
    }
}

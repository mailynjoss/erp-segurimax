package com.serlogin.api.flota.vehiculo.infrastructure.persistence.jdbc;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assumptions.assumeTrue;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.catalog.vehiculo.EstadoVehiculo;
import com.serlogin.api.flota.shared.infrastructure.jdbc.ContextoJdbc;
import com.serlogin.api.flota.vehiculo.domain.Vehiculo;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoConflictException;
import com.serlogin.api.flota.vehiculo.domain.exceptions.VehiculoNotFoundException;
import com.serlogin.api.flota.vehiculo.infrastructure.persistence.jdbc.repository.VehiculoJdbcRepository;
import java.sql.Connection;
import java.time.Instant;
import java.util.UUID;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.jdbc.datasource.DriverManagerDataSource;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Contra la base local de docker compose (rol serlogin_app, con seguridad por fila y la semilla sintética:
 * cooperativas 1 y 2, SERLOGIN 3). Si la base no está disponible, las pruebas se omiten. Cada prueba usa
 * placas únicas; la base local es sintética y se reinicia con "docker compose down -v".
 * Otra base: variables DB_URL, DB_USER y DB_PASSWORD.
 */
class VehiculoJdbcAdapterTest {

    private static final Contexto COOP_1 = Contexto.cooperativa(1L);
    private static final Contexto COOP_2 = Contexto.cooperativa(2L);
    private static final Contexto SERLOGIN = Contexto.plataforma(3L);

    private static VehiculoJdbcAdapter adapter;
    private static JdbcTemplate jdbc;
    private static TransactionTemplate transaccion;
    private static long tipoMoto;

    @BeforeAll
    static void conectar() {
        String url = System.getenv().getOrDefault("DB_URL", "jdbc:postgresql://127.0.0.1:5434/flota_dev");
        DriverManagerDataSource datos = new DriverManagerDataSource(url,
                System.getenv().getOrDefault("DB_USER", "serlogin_app"),
                System.getenv().getOrDefault("DB_PASSWORD", "serlogin_app_local"));
        try (Connection c = datos.getConnection()) {
            assumeTrue(c.isValid(2), "La base local no responde");
        } catch (Exception e) {
            assumeTrue(false, "Base local no disponible (docker compose up -d): " + e.getMessage());
        }
        jdbc = new JdbcTemplate(datos);
        transaccion = new TransactionTemplate(new DataSourceTransactionManager(datos));
        adapter = new VehiculoJdbcAdapter(new VehiculoJdbcRepository(jdbc, transaccion));
        tipoMoto = jdbc.queryForObject("SELECT tipo_vehiculo_id FROM flota.tipo_vehiculo WHERE codigo = 'moto'", Long.class);
    }

    private static String placaNueva() {
        return "T" + UUID.randomUUID().toString().replace("-", "").substring(0, 7).toUpperCase();
    }

    private static Vehiculo nuevo(Contexto contexto, String placa) {
        return Vehiculo.registrar(contexto.orgId(), tipoMoto, placa,
                new Vehiculo.Ficha(77, "AZUL", "MarcaX", "XTZ 125", 2022, null, null, 125));
    }

    // ── guardar y leer ─────────────────────────────────────────────────

    @Test
    void guarda_un_vehiculo_nuevo_con_id_y_lo_lee_igual() {
        Vehiculo guardado = adapter.save(COOP_1, nuevo(COOP_1, placaNueva()));

        assertNotNull(guardado.getVehiculoId());
        Vehiculo leido = adapter.findById(COOP_1, guardado.getVehiculoId()).orElseThrow();
        assertEquals(guardado.getPlaca(), leido.getPlaca());
        assertEquals(1L, leido.getOrgId());
        assertEquals(EstadoVehiculo.OPERATIVO, leido.getEstado());
        assertEquals(0, leido.getKmActuales());
        assertEquals("XTZ 125", leido.getFicha().modelo());
        assertEquals(2022, leido.getAnio());
    }

    @Test
    void al_guardar_la_base_le_crea_su_periodo_de_propiedad() {
        long id = adapter.save(COOP_1, nuevo(COOP_1, placaNueva())).getVehiculoId();

        // Sin declarar la cooperativa la base no devuelve nada (seguridad por fila): se declara en la misma transacción.
        Integer periodos = transaccion.execute(estado -> {
            ContextoJdbc.declarar(jdbc, COOP_1);
            return jdbc.queryForObject(
                    "SELECT count(*) FROM flota.vehiculo_propiedad WHERE vehiculo_id = ? AND org_id = 1 AND hasta IS NULL",
                    Integer.class, id);
        });
        assertEquals(1, periodos);
    }

    // ── aislamiento por cooperativa ────────────────────────────────────

    @Test
    void una_cooperativa_no_ve_los_vehiculos_de_otra() {
        long id = adapter.save(COOP_1, nuevo(COOP_1, placaNueva())).getVehiculoId();

        assertTrue(adapter.findById(COOP_2, id).isEmpty());
        assertTrue(adapter.findAll(COOP_2, true).stream().noneMatch(v -> v.getVehiculoId() == id));
        assertTrue(adapter.findAll(COOP_2, true).stream().allMatch(v -> v.getOrgId() == 2L));
    }

    @Test
    void serlogin_ve_los_vehiculos_de_todas_las_cooperativas() {
        long id1 = adapter.save(COOP_1, nuevo(COOP_1, placaNueva())).getVehiculoId();
        long id2 = adapter.save(COOP_2, nuevo(COOP_2, placaNueva())).getVehiculoId();

        assertTrue(adapter.findById(SERLOGIN, id1).isPresent());
        assertTrue(adapter.findById(SERLOGIN, id2).isPresent());
        assertTrue(adapter.findAll(SERLOGIN, true).stream().map(Vehiculo::getOrgId).distinct().count() >= 2);
    }

    @Test
    void una_organizacion_desconocida_no_ve_nada() {
        assertTrue(adapter.findAll(Contexto.cooperativa(999L), true).isEmpty());
    }

    @Test
    void una_cooperativa_no_puede_modificar_un_vehiculo_ajeno() {
        Vehiculo ajeno = adapter.save(COOP_1, nuevo(COOP_1, placaNueva()));

        assertThrows(VehiculoNotFoundException.class, () -> adapter.save(COOP_2, ajeno.actualizarKm(500)));
        assertEquals(0, adapter.findById(COOP_1, ajeno.getVehiculoId()).orElseThrow().getKmActuales());
    }

    // ── placa única en todo el sistema ─────────────────────────────────

    @Test
    void la_placa_repetida_en_otra_cooperativa_se_rechaza_aunque_no_la_vea() {
        String placa = placaNueva();
        adapter.save(COOP_1, nuevo(COOP_1, placa));

        VehiculoConflictException e = assertThrows(VehiculoConflictException.class,
                () -> adapter.save(COOP_2, nuevo(COOP_2, placa)));
        assertFalse(e.getMessage().toLowerCase().contains("cooperativa"));
    }

    @Test
    void la_placa_de_un_vehiculo_de_baja_se_puede_reutilizar() {
        String placa = placaNueva();
        Vehiculo original = adapter.save(COOP_1, nuevo(COOP_1, placa));
        adapter.save(COOP_1, original.darDeBaja(Instant.now()));

        assertNotNull(adapter.save(COOP_2, nuevo(COOP_2, placa)).getVehiculoId());
    }

    // ── cambios y reglas de la base ────────────────────────────────────

    @Test
    void actualiza_km_y_estado_y_lo_persiste() {
        Vehiculo guardado = adapter.save(COOP_1, nuevo(COOP_1, placaNueva()));
        adapter.save(COOP_1, guardado.actualizarKm(1500).cambiarEstado(EstadoVehiculo.NO_OPERATIVA));

        Vehiculo leido = adapter.findById(COOP_1, guardado.getVehiculoId()).orElseThrow();
        assertEquals(1500, leido.getKmActuales());
        assertEquals(EstadoVehiculo.NO_OPERATIVA, leido.getEstado());
    }

    @Test
    void la_base_rechaza_bajar_el_km_aunque_el_dominio_no_lo_impida() {
        Vehiculo guardado = adapter.save(COOP_1, nuevo(COOP_1, placaNueva()));
        adapter.save(COOP_1, guardado.actualizarKm(2000));
        Vehiculo conKmMenor = Vehiculo.rehydrate(guardado.getVehiculoId(), 1L, tipoMoto, guardado.getPlaca(),
                guardado.getFicha(), 100, EstadoVehiculo.OPERATIVO, null);

        VehiculoConflictException e = assertThrows(VehiculoConflictException.class,
                () -> adapter.save(COOP_1, conKmMenor));
        assertTrue(e.getMessage().contains("no puede bajar"), e.getMessage());
        assertEquals(2000, adapter.findById(COOP_1, guardado.getVehiculoId()).orElseThrow().getKmActuales());
    }

    @Test
    void dar_de_baja_guarda_la_fecha_y_el_vehiculo_ya_no_admite_cambios() {
        Vehiculo guardado = adapter.save(COOP_1, nuevo(COOP_1, placaNueva()));
        Vehiculo baja = adapter.save(COOP_1, guardado.darDeBaja(Instant.parse("2026-11-24T12:00:00Z")));

        Vehiculo leido = adapter.findById(COOP_1, baja.getVehiculoId()).orElseThrow();
        assertEquals(EstadoVehiculo.BAJA, leido.getEstado());
        assertEquals(Instant.parse("2026-11-24T12:00:00Z"), leido.getDeletedAt());
        assertTrue(adapter.findAll(COOP_1, false).stream().noneMatch(v -> v.getVehiculoId().equals(baja.getVehiculoId())));
        assertTrue(adapter.findAll(COOP_1, true).stream().anyMatch(v -> v.getVehiculoId().equals(baja.getVehiculoId())));
    }

    @Test
    void dar_de_baja_un_vehiculo_con_asignacion_vigente_es_un_conflicto_y_no_cambia_nada() {
        // La semilla trae AAA001 asignada a un conductor en la cooperativa 1.
        Vehiculo asignado = adapter.findAll(COOP_1, false).stream()
                .filter(v -> v.getPlaca().equals("AAA001")).findFirst().orElseThrow();

        VehiculoConflictException e = assertThrows(VehiculoConflictException.class,
                () -> adapter.save(COOP_1, asignado.darDeBaja(Instant.now())));
        assertTrue(e.getMessage().contains("asignación vigente"), e.getMessage());
        assertEquals(EstadoVehiculo.OPERATIVO, adapter.findById(COOP_1, asignado.getVehiculoId()).orElseThrow().getEstado());
    }
}

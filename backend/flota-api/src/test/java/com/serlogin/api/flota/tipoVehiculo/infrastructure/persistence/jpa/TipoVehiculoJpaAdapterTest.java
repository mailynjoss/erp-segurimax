package com.serlogin.api.flota.tipoVehiculo.infrastructure.persistence.jpa;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.serlogin.api.flota.shared.BaseLocalDisponible;
import com.serlogin.api.flota.shared.domain.catalog.vehiculo.CategoriaVehiculo;
import com.serlogin.api.flota.tipoVehiculo.domain.TipoVehiculo;
import java.util.List;
import java.util.Optional;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;

/**
 * Contra la base local (rol serlogin_app y catálogo sembrado por el DDL oficial: moto, auto, camioneta, camion,
 * bus). El catálogo es global, sin organización. Si la base no está disponible, las pruebas se omiten.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.NONE)
@ExtendWith(BaseLocalDisponible.class)
class TipoVehiculoJpaAdapterTest {

    @Autowired
    private TipoVehiculoJpaAdapter adapter;

    @Test
    void findAll_devuelve_el_catalogo_sembrado_ordenado_por_id() {
        List<TipoVehiculo> tipos = adapter.findAll();

        assertTrue(tipos.size() >= 5);
        assertEquals("moto", tipos.get(0).getCodigo());
        for (int i = 1; i < tipos.size(); i++) {
            assertTrue(tipos.get(i - 1).getTipoVehiculoId() < tipos.get(i).getTipoVehiculoId());
        }
    }

    @Test
    void findById_convierte_la_fila_a_dominio() {
        Long id = adapter.findAll().get(0).getTipoVehiculoId();

        Optional<TipoVehiculo> moto = adapter.findById(id);

        assertTrue(moto.isPresent());
        assertEquals("moto", moto.get().getCodigo());
        assertEquals("Motocicleta", moto.get().getNombre());
        assertEquals(CategoriaVehiculo.MOTO, moto.get().getCategoria());
        assertTrue(moto.get().isActive());
    }

    @Test
    void findById_de_un_id_inexistente_devuelve_vacio() {
        assertTrue(adapter.findById(-1L).isEmpty());
    }

    @Test
    void existsByCodigo_distingue_codigos_existentes_y_no_existentes() {
        assertTrue(adapter.existsByCodigo("moto"));
        assertFalse(adapter.existsByCodigo("tractor"));
    }

    @Test
    void save_no_escribe_el_catalogo_porque_es_de_serlogin() {
        TipoVehiculo existente = adapter.findAll().get(0);

        assertThrows(UnsupportedOperationException.class, () -> adapter.save(existente));
    }
}

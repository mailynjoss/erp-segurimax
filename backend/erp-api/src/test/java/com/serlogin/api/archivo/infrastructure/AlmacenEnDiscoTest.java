package com.serlogin.api.archivo.infrastructure;

import com.serlogin.api.archivo.infrastructure.disco.AlmacenEnDisco;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.io.InputStream;
import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class AlmacenEnDiscoTest {

    @Test
    void guarda_lee_y_borra(@TempDir Path dir) throws Exception {
        AlmacenEnDisco almacen = new AlmacenEnDisco(dir);
        String clave = almacen.guardar(2, "orden_trabajo", "png", new byte[]{1, 2, 3});
        assertTrue(clave.startsWith("disco:2/orden_trabajo/"));
        try (InputStream in = almacen.abrir(clave)) {
            assertArrayEquals(new byte[]{1, 2, 3}, in.readAllBytes());
        }
        almacen.borrar(clave);
        assertThrows(RuntimeException.class, () -> almacen.abrir(clave));
    }

    @Test
    void una_clave_no_sale_de_la_carpeta(@TempDir Path dir) {
        AlmacenEnDisco almacen = new AlmacenEnDisco(dir);
        assertThrows(IllegalArgumentException.class, () -> almacen.abrir("disco:../../etc/passwd"));
        assertThrows(IllegalArgumentException.class, () -> almacen.abrir("/etc/passwd"));
    }
}

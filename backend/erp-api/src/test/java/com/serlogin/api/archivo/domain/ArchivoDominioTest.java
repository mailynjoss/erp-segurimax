package com.serlogin.api.archivo.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import org.junit.jupiter.api.Test;

import java.nio.charset.StandardCharsets;
import java.util.Arrays;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class ArchivoDominioTest {

    private static byte[] con(byte... inicio) {
        return Arrays.copyOf(inicio, 32);
    }

    @Test
    void el_tipo_se_detecta_por_la_firma() {
        assertEquals(TipoContenido.JPEG, TipoContenido.detectar(con((byte) 0xFF, (byte) 0xD8, (byte) 0xFF)));
        assertEquals(TipoContenido.PNG, TipoContenido.detectar(con((byte) 0x89, (byte) 'P', (byte) 'N', (byte) 'G', (byte) 0x0D, (byte) 0x0A, (byte) 0x1A, (byte) 0x0A)));
        assertEquals(TipoContenido.PDF, TipoContenido.detectar(Arrays.copyOf("%PDF-1.7".getBytes(StandardCharsets.US_ASCII), 32)));
        assertEquals(TipoContenido.WEBP, TipoContenido.detectar(Arrays.copyOf("RIFF\0\0\0\0WEBP".getBytes(StandardCharsets.US_ASCII), 32)));
    }

    @Test
    void un_ejecutable_renombrado_se_rechaza() {
        assertThrows(ValidationException.class, () -> TipoContenido.detectar(con((byte) 'M', (byte) 'Z')));
        assertThrows(ValidationException.class, () -> TipoContenido.detectar(new byte[3]));
    }

    @Test
    void el_nombre_pierde_rutas_y_caracteres_peligrosos() {
        assertEquals("foto moto.png", NombreArchivo.limpiar("../../etc/foto moto.png", TipoContenido.PNG));
        assertEquals("acta.pdf", NombreArchivo.limpiar("C:\\temp\\acta.pdf", TipoContenido.PDF));
        assertEquals("archivo.jpg", NombreArchivo.limpiar("..", TipoContenido.JPEG));
    }

    @Test
    void solo_tres_entidades_admiten_archivos() {
        assertEquals(Entidad.ORDEN_TRABAJO, Entidad.de("orden-trabajo"));
        assertThrows(ValidationException.class, () -> Entidad.de("conductor"));
    }
}

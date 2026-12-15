package com.serlogin.api.archivo.infrastructure.disco;

import com.serlogin.api.archivo.application.out.AlmacenPort;

import java.io.IOException;
import java.io.InputStream;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.time.LocalDate;
import java.util.UUID;

/**
 * Guarda los archivos en una carpeta del servidor (archivos.directorio): &lt;org&gt;/&lt;entidad&gt;/&lt;año-mes&gt;/&lt;uuid&gt;.&lt;ext&gt;.
 * El nombre es aleatorio: el nombre original solo va en la base. La clave nunca sale de la carpeta raíz.
 */
public class AlmacenEnDisco implements AlmacenPort {

    private static final String PREFIJO = "disco:";
    private final Path raiz;

    public AlmacenEnDisco(Path raiz) {
        this.raiz = raiz.toAbsolutePath().normalize();
        try {
            Files.createDirectories(this.raiz);
        } catch (IOException e) {
            throw new UncheckedIOException("No se pudo crear la carpeta de archivos " + this.raiz, e);
        }
    }

    @Override
    public String guardar(long orgId, String entidad, String extension, byte[] contenido) {
        LocalDate hoy = LocalDate.now();
        String relativa = orgId + "/" + entidad + "/" + String.format("%d-%02d", hoy.getYear(), hoy.getMonthValue())
                + "/" + UUID.randomUUID() + "." + extension;
        Path destino = resolver(relativa);
        try {
            Files.createDirectories(destino.getParent());
            Files.write(destino, contenido, StandardOpenOption.CREATE_NEW);
        } catch (IOException e) {
            throw new UncheckedIOException("No se pudo guardar el archivo", e);
        }
        return PREFIJO + relativa;
    }

    @Override
    public InputStream abrir(String clave) {
        try {
            return Files.newInputStream(resolver(relativa(clave)));
        } catch (IOException e) {
            throw new UncheckedIOException("El archivo no está en el almacén", e);
        }
    }

    @Override
    public void borrar(String clave) {
        try {
            Files.deleteIfExists(resolver(relativa(clave)));
        } catch (IOException e) {
            throw new UncheckedIOException("No se pudo borrar el archivo", e);
        }
    }

    private static String relativa(String clave) {
        if (clave == null || !clave.startsWith(PREFIJO)) {
            throw new IllegalArgumentException("Clave de archivo desconocida");
        }
        return clave.substring(PREFIJO.length());
    }

    private Path resolver(String relativa) {
        Path p = raiz.resolve(relativa).normalize();
        if (!p.startsWith(raiz)) {
            throw new IllegalArgumentException("Ruta de archivo fuera del almacén");
        }
        return p;
    }
}

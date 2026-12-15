package com.serlogin.api;

import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Pattern;
import java.util.stream.Stream;

import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Guarda la arquitectura hexagonal de erp-api: el centro (domain y application) no depende de frameworks ni de la
 * infraestructura, y domain no depende de application. Si alguien la rompe, esta prueba falla con la lista de
 * archivos culpables.
 */
class ArquitecturaHexagonalTest {

    private static final Path FUENTES = Path.of("src/main/java/com/serlogin/api");
    private static final Pattern FRAMEWORKS = Pattern.compile(
            "^import (org\\.springframework|jakarta\\.|java\\.sql|javax\\.sql|org\\.postgresql|com\\.nimbusds|com\\.zaxxer)",
            Pattern.MULTILINE);
    private static final Pattern INFRAESTRUCTURA = Pattern.compile("^import com\\.serlogin\\.api\\..*\\.infrastructure\\.",
            Pattern.MULTILINE);
    private static final Pattern APLICACION = Pattern.compile("^import com\\.serlogin\\.api\\.[a-z]+\\.application\\.",
            Pattern.MULTILINE);

    @Test
    void domain_y_application_no_dependen_de_frameworks_ni_de_infraestructura() throws IOException {
        List<String> malos = new ArrayList<>();
        for (Path f : fuentes()) {
            String ruta = f.toString().replace('\\', '/');
            boolean centro = ruta.contains("/domain/") || ruta.contains("/application/");
            if (!centro) {
                continue;
            }
            String codigo = Files.readString(f);
            if (FRAMEWORKS.matcher(codigo).find()) {
                malos.add(ruta + " importa un framework o JDBC");
            }
            if (INFRAESTRUCTURA.matcher(codigo).find()) {
                malos.add(ruta + " importa de infrastructure");
            }
            if (ruta.contains("/domain/") && APLICACION.matcher(codigo).find()) {
                malos.add(ruta + " (domain) importa de application");
            }
        }
        assertTrue(malos.isEmpty(), "Se rompió la arquitectura hexagonal:\n" + String.join("\n", malos));
    }

    @Test
    void cada_modulo_tiene_sus_tres_capas() throws IOException {
        List<String> faltan = new ArrayList<>();
        for (String modulo : List.of("acceso", "inventario", "ordenes", "archivo", "usuarios")) {
            for (String capa : List.of("domain", "application", "infrastructure")) {
                if (!Files.isDirectory(FUENTES.resolve(modulo).resolve(capa))) {
                    faltan.add(modulo + "/" + capa);
                }
            }
        }
        assertTrue(faltan.isEmpty(), "Faltan capas: " + faltan);
    }

    private static List<Path> fuentes() throws IOException {
        try (Stream<Path> s = Files.walk(FUENTES)) {
            return s.filter(p -> p.toString().endsWith(".java")).toList();
        }
    }
}

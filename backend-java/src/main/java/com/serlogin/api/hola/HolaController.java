package com.serlogin.api.hola;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.Map;

// @RestController es el equivalente a escribir "const router = express.Router()"
// y decirle a Express: "todo lo que devuelvan mis funciones, mándalo como JSON".
// Spring, al arrancar, escanea el paquete y encuentra esta clase solo porque
// tiene esta anotación encima — no hay que registrarla en ningún sitio a mano.
@RestController
public class HolaController {

    // @GetMapping("/api/hola") es literalmente tu app.get('/api/hola', (req, res) => {...})
    // El método puede llamarse como quieras: Spring no mira el nombre, mira la anotación.
    @GetMapping("/api/hola")
    public Map<String, String> hola() {
        // Igual que "res.json({...})" en Express: devolver un objeto Java aquí
        // hace que Spring lo convierta a JSON automáticamente antes de enviarlo.
        return Map.of("mensaje", "Hola desde Spring Boot");
    }
}

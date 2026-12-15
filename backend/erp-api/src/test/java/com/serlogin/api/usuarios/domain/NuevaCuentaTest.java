package com.serlogin.api.usuarios.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import org.junit.jupiter.api.Test;

import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

class NuevaCuentaTest {

    private static NuevaCuenta cuenta(String tipo, String documento, String email, List<Long> roles, String clave) {
        return new NuevaCuenta(tipo, documento, "Ana Pérez", email, roles, clave);
    }

    @Test
    void normaliza_correo_y_usa_cedula_por_defecto() {
        NuevaCuenta c = cuenta(null, "0911111111", " Ana@Coop.TEST ", List.of(5L), null);
        assertEquals("cedula", c.tipoDocumento());
        assertEquals("ana@coop.test", c.email());
    }

    @Test
    void documento_segun_su_tipo() {
        assertThrows(ValidationException.class, () -> cuenta("cedula", "12345", "a@b.co", List.of(5L), null));
        assertThrows(ValidationException.class, () -> cuenta("ruc", "0911111111", "a@b.co", List.of(5L), null));
        assertThrows(ValidationException.class, () -> cuenta("dni", "0911111111", "a@b.co", List.of(5L), null));
    }

    @Test
    void correo_rol_y_clave_temporal() {
        assertThrows(ValidationException.class, () -> cuenta(null, "0911111111", "sin-arroba", List.of(5L), null));
        assertThrows(ValidationException.class, () -> cuenta(null, "0911111111", "a@b.co", List.of(), null));
        assertThrows(ValidationException.class, () -> cuenta(null, "0911111111", "a@b.co", List.of(5L), "corta"));
    }
}

package com.serlogin.api.acceso.domain;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

class HuellasTest {

    @Test
    void sha256_coincide_con_el_ejemplo_de_pkce_del_rfc_7636() {
        // RFC 7636, apéndice B: el challenge S256 del verifier de ejemplo.
        assertEquals("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM",
                Huellas.sha256("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"));
    }

    @Test
    void cada_secreto_nuevo_es_distinto_y_de_43_caracteres() {
        String a = Huellas.nuevoSecreto();
        String b = Huellas.nuevoSecreto();
        assertNotEquals(a, b);
        assertEquals(43, a.length());
    }

    @Test
    void challenge_y_verifier_con_formato_del_rfc() {
        assertTrue(Huellas.challengeValido("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"));
        assertFalse(Huellas.challengeValido("corto"));
        assertFalse(Huellas.challengeValido(null));
        assertTrue(Huellas.verifierValido("dBjftJeZ4CVP-1B0FVy-q6rgLKPN7qsuqMPGdV-2OF8"));
        assertFalse(Huellas.verifierValido("con espacios no vale".repeat(3)));
    }
}

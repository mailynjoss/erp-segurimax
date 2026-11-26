package com.serlogin.api.flota.shared.domain.validation;

/** Normalización de textos para el dominio: una sola definición de "vacío" para todos los agregados. */
public final class Textos {

    private Textos() {
    }

    /** Texto sin espacios en los extremos; si queda vacío (o es null) devuelve null. */
    public static String opcional(String texto) {
        if (texto == null) {
            return null;
        }
        // El espacio duro (U+00A0, típico al pegar desde Word o Excel) no cuenta como espacio para Java:
        // se cambia por uno normal antes de recortar.
        String limpio = texto.replace(' ', ' ').strip();
        return limpio.isEmpty() ? null : limpio;
    }

    /** ¿Falta el texto? Es null, vacío o solo espacios (de cualquier tipo). */
    public static boolean vacio(String texto) {
        return opcional(texto) == null;
    }
}

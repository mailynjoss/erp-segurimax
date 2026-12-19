package com.serlogin.api.archivo.domain;

/** El nombre original se guarda solo para mostrarlo: sin rutas, sin caracteres de control y de largo acotado. */
public final class NombreArchivo {

    private NombreArchivo() {
    }

    public static String limpiar(String original, TipoContenido tipo) {
        String n = original == null ? "" : original;
        n = n.substring(Math.max(n.lastIndexOf('/'), n.lastIndexOf('\\')) + 1);
        n = n.replaceAll("[\\p{Cntrl}\"<>|:*?]", "").strip();
        if (n.isEmpty() || n.equals(".") || n.equals("..")) {
            n = "archivo." + tipo.extension();
        }
        return n.length() > 150 ? n.substring(n.length() - 150) : n;
    }
}

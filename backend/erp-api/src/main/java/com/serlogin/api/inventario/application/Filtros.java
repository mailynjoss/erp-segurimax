package com.serlogin.api.inventario.application;

import java.time.LocalDate;

/** Filtros de las listas. Todos opcionales; la página empieza en 0. */
public final class Filtros {

    private Filtros() {
    }

    public record Productos(String texto, Long categoriaId, Boolean activo, boolean bajoMinimo, int pagina, int tamano) {
    }

    public record Kardex(Long productoId, Long bodegaId, LocalDate desde, LocalDate hasta, int pagina, int tamano) {
    }

    public record Compras(Long proveedorId, String estado, LocalDate desde, LocalDate hasta, String texto, int pagina,
                          int tamano) {
    }

    public record Movimientos(String tipo, String estado, Long bodegaId, LocalDate desde, LocalDate hasta, int pagina,
                              int tamano) {
    }

    /** Página entre 0 y lo que haga falta; tamaño entre 1 y 200 (por defecto 50). */
    public static int tamano(Integer t) {
        return t == null ? 50 : Math.max(1, Math.min(200, t));
    }

    public static int pagina(Integer p) {
        return p == null ? 0 : Math.max(0, p);
    }
}

package com.serlogin.api.acceso.infrastructure.web;

import org.springframework.http.server.PathContainer;
import org.springframework.web.util.pattern.PathPattern;
import org.springframework.web.util.pattern.PathPatternParser;

import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/**
 * Qué permiso de CENTRAL ("modulo:accion") exige cada ruta de la API. Está todo en un solo lugar para poder revisarlo:
 * una ruta /api/** que no esté aquí se rechaza (403), así una pantalla nueva no queda abierta por olvido.
 * "*" = basta con estar autenticado. La regla más específica va primero: gana la primera que coincide.
 */
public final class ReglasDePermiso {

    public static final String AUTENTICADO = "*";

    private record Regla(String metodo, PathPattern patron, String permiso) {
    }

    private final List<Regla> reglas = new ArrayList<>();
    private final PathPatternParser parser = PathPatternParser.defaultInstance;

    public ReglasDePermiso regla(String metodo, String patron, String permiso) {
        reglas.add(new Regla(metodo, parser.parse(patron), permiso));
        return this;
    }

    public Optional<String> permisoPara(String metodo, String ruta) {
        PathContainer camino = PathContainer.parsePath(ruta);
        return reglas.stream()
                .filter(r -> (r.metodo().equals("*") || r.metodo().equalsIgnoreCase(metodo)) && r.patron().matches(camino))
                .map(Regla::permiso)
                .findFirst();
    }

    /** Las reglas de la Fase 1. */
    public static ReglasDePermiso fase1() {
        return new ReglasDePermiso()
                // ── quien soy ──
                .regla("GET", "/api/me", AUTENTICADO)
                .regla("POST", "/api/logout", AUTENTICADO)
                .regla("GET", "/api/busqueda", AUTENTICADO)   // cada resultado se filtra por sus propios permisos

                // ── usuarios y roles (CENTRAL) ──
                .regla("GET", "/api/usuarios/**", "central.usuarios:leer")
                .regla("POST", "/api/usuarios", "central.usuarios:crear")
                .regla("*", "/api/usuarios/**", "central.usuarios:actualizar")
                .regla("GET", "/api/roles", "central.roles:leer")

                // ── flota (dominios de flota-api) ──
                .regla("GET", "/api/flota/tipo-vehiculo/**", AUTENTICADO)
                .regla("GET", "/api/flota/vehiculo/**", "flota.vehiculos:leer")
                .regla("POST", "/api/flota/vehiculo", "flota.vehiculos:crear")
                .regla("POST", "/api/flota/vehiculo/{id}/baja", "flota.vehiculos:eliminar")
                .regla("PATCH", "/api/flota/vehiculo/{id}/**", "flota.vehiculos:actualizar")
                .regla("PUT", "/api/flota/vehiculo/{id}", "flota.vehiculos:actualizar")
                .regla("GET", "/api/flota/cooperativa/**", "flota.cooperativas:leer")
                .regla("POST", "/api/flota/cooperativa", "flota.cooperativas:crear")
                .regla("POST", "/api/flota/cooperativa/{id}/**", "flota.cooperativas:actualizar")
                .regla("GET", "/api/flota/agencia/**", "flota.agencias:leer")
                .regla("POST", "/api/flota/agencia", "flota.agencias:crear")
                .regla("PUT", "/api/flota/agencia/{id}", "flota.agencias:actualizar")
                .regla("POST", "/api/flota/agencia/{id}/**", "flota.agencias:actualizar")
                .regla("GET", "/api/flota/traslado/**", "flota.traslados:leer")
                .regla("POST", "/api/flota/traslado", "flota.traslados:crear")
                .regla("GET", "/api/flota/asignacion/**", "flota.asignaciones:leer")
                .regla("POST", "/api/flota/asignacion/**", "flota.asignaciones:crear")
                .regla("PATCH", "/api/flota/asignacion/**", "flota.asignaciones:crear")

                // ── inventario ──
                .regla("GET", "/api/inventario/categorias/**", "inventario.productos:leer")
                .regla("GET", "/api/inventario/marcas/**", "inventario.productos:leer")
                .regla("GET", "/api/inventario/productos/**", "inventario.productos:leer")
                .regla("*", "/api/inventario/categorias/**", "inventario.productos:crear")
                .regla("*", "/api/inventario/marcas/**", "inventario.productos:crear")
                .regla("POST", "/api/inventario/productos", "inventario.productos:crear")
                .regla("*", "/api/inventario/productos/**", "inventario.productos:actualizar")
                .regla("GET", "/api/inventario/bodegas/**", "inventario.productos:leer")
                .regla("*", "/api/inventario/bodegas/**", "inventario.productos:actualizar")
                .regla("GET", "/api/inventario/stock/**", "inventario.productos:leer")
                .regla("GET", "/api/inventario/kardex/**", "inventario.kardex:leer")
                .regla("GET", "/api/inventario/proveedores/**", "inventario.compras:leer")
                .regla("*", "/api/inventario/proveedores/**", "inventario.compras:crear")
                .regla("GET", "/api/inventario/compras/**", "inventario.compras:leer")
                .regla("POST", "/api/inventario/compras/{id}/anular", "inventario.compras:aprobar")
                .regla("*", "/api/inventario/compras/**", "inventario.compras:crear")
                .regla("GET", "/api/inventario/movimientos/**", "inventario.traslados:leer")
                .regla("POST", "/api/inventario/movimientos/{id}/recibir", "inventario.ordenes:crear")
                .regla("POST", "/api/inventario/movimientos/{id}/anular", "inventario.compras:aprobar")
                .regla("*", "/api/inventario/movimientos/**", "inventario.traslados:crear")

                // ── órdenes de trabajo ──
                .regla("GET", "/api/ordenes/parametros-aceite", "inventario.ordenes:leer")
                .regla("PUT", "/api/ordenes/parametros-aceite", "inventario.ordenes:aprobar")
                .regla("GET", "/api/ordenes/historial/**", "inventario.ordenes:leer")
                .regla("GET", "/api/ordenes/aceite", "inventario.ordenes:leer")
                .regla("GET", "/api/ordenes/**", "inventario.ordenes:leer")
                .regla("POST", "/api/ordenes", "inventario.ordenes:crear")
                .regla("POST", "/api/ordenes/{id}/anular", "inventario.ordenes:aprobar")
                .regla("*", "/api/ordenes/**", "inventario.ordenes:actualizar")

                // ── archivos: el permiso depende de la entidad; lo revisa el controlador ──
                .regla("*", "/api/archivos/**", AUTENTICADO);
    }
}

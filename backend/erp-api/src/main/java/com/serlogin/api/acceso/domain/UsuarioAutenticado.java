package com.serlogin.api.acceso.domain;

import java.util.Set;
import java.util.UUID;

/**
 * Quién llama, tal como lo dice un token de acceso válido. usuarioId y orgId son los de serlogin_central, que son
 * los mismos de registry en serlogin_erp (réplica con los mismos ids). plataforma = la organización es SERLOGIN.
 * permisos son los códigos "modulo:accion" de su rol en esta aplicación (p. ej. "inventario.compras:crear").
 */
public record UsuarioAutenticado(long usuarioId, UUID uuid, long orgId, boolean plataforma, Set<String> permisos,
                                 UUID sesionId) {

    public UsuarioAutenticado {
        permisos = permisos == null ? Set.of() : Set.copyOf(permisos);
    }

    public boolean tiene(String permiso) {
        return permisos.contains(permiso);
    }
}

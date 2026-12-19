package com.serlogin.api.acceso.application.out;

/**
 * Ítem 1.7: el negocio (serlogin_erp) apunta a registry.organizacion y registry.usuario, réplicas con los MISMOS
 * ids que serlogin_central. Antes de entregar un token, la cuenta y su organización se copian (o actualizan) en
 * registry, para que las llaves foráneas y la seguridad por fila del ERP las reconozcan.
 */
public interface ReplicaRegistryPort {

    void replicar(OrganizacionReplica organizacion, UsuarioReplica usuario);

    record OrganizacionReplica(long orgId, String slug, String nombre, String tipo, String estado) {
    }

    record UsuarioReplica(long usuarioId, long orgId, String nombres, String email, String estado) {
    }
}

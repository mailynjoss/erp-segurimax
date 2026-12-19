package com.serlogin.api.acceso.application.out;

import com.serlogin.api.acceso.application.out.ReplicaRegistryPort.OrganizacionReplica;
import com.serlogin.api.acceso.application.out.ReplicaRegistryPort.UsuarioReplica;

/** Lo que central entrega para replicar (app.replica_organizacion, app.replica_usuario). */
public interface ReplicaCentralPort {

    OrganizacionReplica organizacion(long orgId);

    UsuarioReplica usuario(long usuarioId);
}

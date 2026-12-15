package com.serlogin.api.usuarios.application.out;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.usuarios.domain.NuevaCuenta;

import java.util.List;
import java.util.Optional;

/** Cuentas y roles en serlogin_central, con el contexto de quien administra (la seguridad por fila decide qué ve). */
public interface UsuariosCentralPort {

    List<Cuenta> cuentas(Contexto c, long orgId);

    Optional<Cuenta> cuenta(Contexto c, long usuarioId);

    List<Rol> roles(Contexto c, long orgId);

    /**
     * Crea la persona (o reutiliza la suya), la cuenta y sus roles. Si la persona aún no tenía contraseña, guarda
     * hashClave como temporal (credencialNueva = true); si ya tenía, conserva la suya.
     */
    Creada crear(Contexto c, long orgId, NuevaCuenta cuenta, String hashClave);

    record Creada(long usuarioId, boolean credencialNueva) {
    }

    /** Deja vigentes exactamente esos roles: cierra los que sobran y otorga los que faltan. */
    void cambiarRoles(Contexto c, long usuarioId, List<Long> roles);

    void cambiarEstado(Contexto c, long usuarioId, String estado);

    record Cuenta(long usuarioId, long orgId, String nombres, String email, String tipoDocumento, String documento,
                  String estado, List<Rol> roles) {
    }

    record Rol(long id, String nombre, String descripcion, boolean global) {
    }
}

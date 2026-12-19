package com.serlogin.api.usuarios.application;

import com.serlogin.api.acceso.application.out.ContrasenaPort;
import com.serlogin.api.acceso.application.out.ReplicaCentralPort;
import com.serlogin.api.acceso.application.out.ReplicaRegistryPort;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.NotFoundException;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.usuarios.application.out.UsuariosCentralPort;
import com.serlogin.api.usuarios.application.out.UsuariosCentralPort.Cuenta;
import com.serlogin.api.usuarios.application.out.UsuariosCentralPort.Rol;
import com.serlogin.api.usuarios.domain.NuevaCuenta;

import java.security.SecureRandom;
import java.util.List;

/**
 * Usuarios y roles (ítem 1.1). Solo SERLOGIN administra cuentas: la base solo le deja a la plataforma crear personas y
 * credenciales. Cada cambio se replica en registry del ERP para que el negocio reconozca a la persona.
 */
public class UsuariosService {

    private static final String LETRAS = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789";
    private static final SecureRandom AZAR = new SecureRandom();

    private final UsuariosCentralPort central;
    private final ContrasenaPort contrasenas;
    private final ReplicaCentralPort replicaCentral;
    private final ReplicaRegistryPort replicaRegistry;

    public UsuariosService(UsuariosCentralPort central, ContrasenaPort contrasenas, ReplicaCentralPort replicaCentral,
                           ReplicaRegistryPort replicaRegistry) {
        this.central = central;
        this.contrasenas = contrasenas;
        this.replicaCentral = replicaCentral;
        this.replicaRegistry = replicaRegistry;
    }

    public List<Cuenta> cuentas(Contexto c, Long orgId) {
        return central.cuentas(c, c.orgObjetivo(orgId));
    }

    public Cuenta cuenta(Contexto c, long usuarioId) {
        return central.cuenta(c, usuarioId).orElseThrow(() -> new NotFoundException("No existe el usuario " + usuarioId));
    }

    public List<Rol> roles(Contexto c, Long orgId) {
        return central.roles(c, c.orgObjetivo(orgId));
    }

    /**
     * Resultado del alta: la cuenta y, si se generó y guardó, la contraseña temporal (se muestra una sola vez). Si la
     * persona ya tenía cuenta en otra organización, entra con su contraseña de siempre.
     */
    public record Alta(Cuenta cuenta, String claveTemporal) {
    }

    public Alta crear(Contexto c, Long orgId, NuevaCuenta nueva) {
        c.exigirPlataforma("crear cuentas de usuario");
        long org = c.orgObjetivo(orgId);
        validarRoles(c, org, nueva.roles());
        String clave = nueva.claveTemporal() != null ? nueva.claveTemporal() : generarClave();
        UsuariosCentralPort.Creada creada = central.crear(c, org, nueva, contrasenas.huella(clave));
        replicar(creada.usuarioId());
        // La clave generada se entrega una sola vez, y solo si de verdad quedó guardada.
        boolean mostrar = creada.credencialNueva() && nueva.claveTemporal() == null;
        return new Alta(cuenta(c, creada.usuarioId()), mostrar ? clave : null);
    }

    public Cuenta cambiarRoles(Contexto c, long usuarioId, List<Long> roles) {
        c.exigirPlataforma("cambiar roles");
        Cuenta actual = cuenta(c, usuarioId);
        if (roles == null || roles.isEmpty()) {
            throw new ValidationException("La cuenta necesita al menos un rol; para quitarle el acceso, desactívela");
        }
        validarRoles(c, actual.orgId(), roles);
        central.cambiarRoles(c, usuarioId, roles);
        return cuenta(c, usuarioId);
    }

    public Cuenta activar(Contexto c, long usuarioId, boolean activo) {
        c.exigirPlataforma(activo ? "activar cuentas" : "desactivar cuentas");
        cuenta(c, usuarioId);
        if (!activo && c.usuarioId() != null && c.usuarioId() == usuarioId) {
            throw new ValidationException("No puede desactivar su propia cuenta");
        }
        central.cambiarEstado(c, usuarioId, activo ? "activo" : "inactivo");
        replicar(usuarioId);
        return cuenta(c, usuarioId);
    }

    private void validarRoles(Contexto c, long org, List<Long> roles) {
        List<Long> validos = central.roles(c, org).stream().map(Rol::id).toList();
        for (Long r : roles) {
            if (!validos.contains(r)) {
                throw new ValidationException("El rol " + r + " no existe o no se puede asignar en esa organización");
            }
        }
    }

    private void replicar(long usuarioId) {
        ReplicaRegistryPort.UsuarioReplica u = replicaCentral.usuario(usuarioId);
        replicaRegistry.replicar(replicaCentral.organizacion(u.orgId()), u);
    }

    private static String generarClave() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 14; i++) {
            sb.append(LETRAS.charAt(AZAR.nextInt(LETRAS.length())));
        }
        return sb.toString();
    }
}

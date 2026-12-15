package com.serlogin.api.usuarios.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.flota.shared.domain.validation.Textos;

import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * Alta de una cuenta: la persona (por su documento) y su cuenta en una organización con uno o más roles. La primera vez
 * recibe una contraseña temporal que debe cambiar al entrar. Si la persona ya existe con ese documento, se reutiliza
 * solo si el correo coincide (lo decide central.persona_asegurar).
 */
public record NuevaCuenta(String tipoDocumento, String documento, String nombres, String email, List<Long> roles,
                          String claveTemporal) {

    private static final Set<String> TIPOS = Set.of("cedula", "ruc", "pasaporte");

    public NuevaCuenta {
        tipoDocumento = tipoDocumento == null ? "cedula" : tipoDocumento.strip().toLowerCase(Locale.ROOT);
        if (!TIPOS.contains(tipoDocumento)) {
            throw new ValidationException("El tipo de documento debe ser cedula, ruc o pasaporte");
        }
        documento = Textos.opcional(documento);
        if (documento == null) {
            throw ValidationException.required("documento");
        }
        if (tipoDocumento.equals("cedula") && !documento.matches("\\d{10}")) {
            throw new ValidationException("La cédula tiene 10 dígitos");
        }
        if (tipoDocumento.equals("ruc") && !documento.matches("\\d{13}")) {
            throw new ValidationException("El RUC tiene 13 dígitos");
        }
        nombres = Textos.opcional(nombres);
        if (nombres == null) {
            throw ValidationException.required("nombres");
        }
        email = Textos.opcional(email);
        if (email == null || !email.matches("[^@\\s]+@[^@\\s]+\\.[^@\\s]+")) {
            throw new ValidationException("El correo no es válido");
        }
        email = email.toLowerCase(Locale.ROOT);
        if (roles == null || roles.isEmpty()) {
            throw new ValidationException("La cuenta necesita al menos un rol");
        }
        roles = List.copyOf(roles);
        if (claveTemporal != null && claveTemporal.length() < 10) {
            throw new ValidationException("La contraseña temporal debe tener al menos 10 caracteres");
        }
    }
}

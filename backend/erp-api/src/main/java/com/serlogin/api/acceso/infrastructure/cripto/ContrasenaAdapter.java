package com.serlogin.api.acceso.infrastructure.cripto;

import com.serlogin.api.acceso.application.out.ContrasenaPort;
import org.springframework.security.crypto.argon2.Argon2PasswordEncoder;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.stereotype.Component;

/**
 * argon2id para las huellas nuevas (parámetros recomendados por Spring Security 5.8+: 16 MB, 2 iteraciones).
 * Las huellas bcrypt ($2a$, $2b$, $2y$) del sistema anterior siguen siendo válidas.
 */
@Component
public class ContrasenaAdapter implements ContrasenaPort {

    private final Argon2PasswordEncoder argon2 = Argon2PasswordEncoder.defaultsForSpringSecurity_v5_8();
    private final BCryptPasswordEncoder bcrypt = new BCryptPasswordEncoder();

    @Override
    public boolean coincide(String clave, String huella) {
        if (clave == null || huella == null) {
            return false;
        }
        try {
            if (huella.startsWith("$argon2")) {
                return argon2.matches(clave, huella);
            }
            if (huella.startsWith("$2a$") || huella.startsWith("$2b$") || huella.startsWith("$2y$")) {
                return bcrypt.matches(clave, huella);
            }
        } catch (IllegalArgumentException e) {
            return false;
        }
        return false;
    }

    @Override
    public boolean convieneRehacer(String huella) {
        return huella == null || !huella.startsWith("$argon2id$") || argon2.upgradeEncoding(huella);
    }

    @Override
    public String huella(String clave) {
        return argon2.encode(clave);
    }
}

package com.serlogin.api.acceso.application.out;

/** Huellas de contraseña: argon2id para las nuevas; las bcrypt existentes siguen valiendo y se cambian al entrar. */
public interface ContrasenaPort {

    boolean coincide(String clave, String huella);

    /** true si la huella no es argon2id con los parámetros actuales: conviene rehacerla tras un login correcto. */
    boolean convieneRehacer(String huella);

    String huella(String clave);
}

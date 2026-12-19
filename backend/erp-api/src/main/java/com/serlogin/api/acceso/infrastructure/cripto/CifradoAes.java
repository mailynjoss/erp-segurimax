package com.serlogin.api.acceso.infrastructure.cripto;

import javax.crypto.Cipher;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.Base64;

/**
 * AES-256-GCM para lo que la base guarda cifrado (la clave privada de firma). Formato: "v1:" + base64(iv || cifrado),
 * con iv de 12 bytes al azar. La clave (32 bytes en base64) viene del entorno (ACCESO_CLAVE_CIFRADO), nunca de la base
 * ni del repositorio.
 */
public class CifradoAes {

    private static final String PREFIJO = "v1:";
    private static final SecureRandom AZAR = new SecureRandom();
    private final SecretKeySpec clave;

    public CifradoAes(String claveBase64) {
        if (claveBase64 == null || claveBase64.isBlank()) {
            throw new IllegalStateException("Falta acceso.clave-cifrado (ACCESO_CLAVE_CIFRADO): 32 bytes en base64");
        }
        byte[] b = Base64.getDecoder().decode(claveBase64.strip());
        if (b.length != 32) {
            throw new IllegalStateException("acceso.clave-cifrado debe tener 32 bytes (256 bits) en base64");
        }
        this.clave = new SecretKeySpec(b, "AES");
    }

    public String cifrar(String texto) {
        try {
            byte[] iv = new byte[12];
            AZAR.nextBytes(iv);
            Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
            c.init(Cipher.ENCRYPT_MODE, clave, new GCMParameterSpec(128, iv));
            byte[] cifrado = c.doFinal(texto.getBytes(StandardCharsets.UTF_8));
            return PREFIJO + Base64.getEncoder().encodeToString(
                    ByteBuffer.allocate(iv.length + cifrado.length).put(iv).put(cifrado).array());
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException("No se pudo cifrar", e);
        }
    }

    public String descifrar(String guardado) {
        if (guardado == null || !guardado.startsWith(PREFIJO)) {
            throw new IllegalStateException("Valor cifrado con un formato desconocido");
        }
        try {
            byte[] todo = Base64.getDecoder().decode(guardado.substring(PREFIJO.length()));
            Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
            c.init(Cipher.DECRYPT_MODE, clave, new GCMParameterSpec(128, todo, 0, 12));
            return new String(c.doFinal(todo, 12, todo.length - 12), StandardCharsets.UTF_8);
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException("No se pudo descifrar: ¿cambió ACCESO_CLAVE_CIFRADO?", e);
        }
    }
}

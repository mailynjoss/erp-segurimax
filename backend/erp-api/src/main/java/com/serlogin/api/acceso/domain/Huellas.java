package com.serlogin.api.acceso.domain;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.regex.Pattern;

/**
 * Valores secretos de un solo uso (código de autorización, refresh token): se entregan al cliente y en la base
 * solo se guarda su huella SHA-256 (base64url sin relleno, el mismo formato que oauth.pkce_s256).
 */
public final class Huellas {

    private static final SecureRandom AZAR = new SecureRandom();
    private static final Pattern CHALLENGE = Pattern.compile("^[A-Za-z0-9_-]{43}$");
    private static final Pattern VERIFIER = Pattern.compile("^[A-Za-z0-9._~-]{43,128}$");

    private Huellas() {
    }

    /** 32 bytes al azar en base64url: 256 bits, imposible de adivinar. */
    public static String nuevoSecreto() {
        byte[] b = new byte[32];
        AZAR.nextBytes(b);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(b);
    }

    public static String sha256(String valor) {
        try {
            byte[] h = MessageDigest.getInstance("SHA-256").digest(valor.getBytes(StandardCharsets.US_ASCII));
            return Base64.getUrlEncoder().withoutPadding().encodeToString(h);
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }

    /** code_challenge S256: 43 caracteres base64url (RFC 7636). */
    public static boolean challengeValido(String challenge) {
        return challenge != null && CHALLENGE.matcher(challenge).matches();
    }

    /** code_verifier: 43 a 128 caracteres sin reservar (RFC 7636 §4.1). */
    public static boolean verifierValido(String verifier) {
        return verifier != null && VERIFIER.matcher(verifier).matches();
    }
}

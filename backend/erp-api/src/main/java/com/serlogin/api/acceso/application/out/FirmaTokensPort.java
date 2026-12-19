package com.serlogin.api.acceso.application.out;

import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

/** Firma y verifica los tokens de acceso (JWT) con las claves de oauth.clave_firma. */
public interface FirmaTokensPort {

    String firmar(TokenAcceso token);

    /** Vacío si la firma, el emisor, la audiencia o la vigencia no son válidos. */
    Optional<TokenAcceso> verificar(String jwt);

    /** JWKS público: la clave activa y las retiradas que aún pueden tener tokens vivos. */
    Map<String, Object> jwks();

    record TokenAcceso(UUID sujeto, long orgId, boolean plataforma, UUID sesionId, List<String> permisos,
                       String jti, Instant emitido, Instant expira) {
    }
}

package com.serlogin.api.acceso.infrastructure.cripto;

import com.nimbusds.jose.JOSEException;
import com.nimbusds.jose.JOSEObjectType;
import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.ECDSASigner;
import com.nimbusds.jose.crypto.ECDSAVerifier;
import com.nimbusds.jose.jwk.Curve;
import com.nimbusds.jose.jwk.ECKey;
import com.nimbusds.jose.jwk.JWK;
import com.nimbusds.jose.jwk.gen.ECKeyGenerator;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import com.serlogin.api.acceso.application.out.FirmaTokensPort;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort.ClaveFirma;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort.ClavePublica;

import java.text.ParseException;
import java.time.Clock;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Date;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Tokens de acceso JWT firmados con ES256 y las claves de oauth.clave_firma. La privada se guarda cifrada (AES-GCM)
 * y la pública como JWK. Si no hay clave activa, se genera una al primer uso (app.clave_firma_rotar). Para verificar
 * se aceptan la activa y las retiradas (siguen publicándose mientras haya tokens suyos vivos); una revocada, no.
 */
public class FirmaJwtAdapter implements FirmaTokensPort {

    private static final long TOLERANCIA_RELOJ_SEG = 30;

    private final IdentidadCentralPort central;
    private final CifradoAes cifrado;
    private final String emisor;
    private final String audiencia;
    private final Clock reloj;

    private volatile ECKey firmante;
    private final Map<String, ECKey> publicas = new ConcurrentHashMap<>();

    public FirmaJwtAdapter(IdentidadCentralPort central, CifradoAes cifrado, String emisor, String audiencia, Clock reloj) {
        this.central = central;
        this.cifrado = cifrado;
        this.emisor = emisor;
        this.audiencia = audiencia;
        this.reloj = reloj;
    }

    @Override
    public String firmar(TokenAcceso t) {
        ECKey clave = claveDeFirma();
        JWTClaimsSet claims = new JWTClaimsSet.Builder()
                .issuer(emisor)
                .audience(audiencia)
                .subject(t.sujeto().toString())
                .jwtID(t.jti())
                .issueTime(Date.from(t.emitido()))
                .notBeforeTime(Date.from(t.emitido()))
                .expirationTime(Date.from(t.expira()))
                .claim("org", t.orgId())
                .claim("plat", t.plataforma())
                .claim("sid", t.sesionId() == null ? null : t.sesionId().toString())
                .claim("perm", t.permisos())
                .build();
        try {
            SignedJWT jwt = new SignedJWT(new JWSHeader.Builder(JWSAlgorithm.ES256)
                    .keyID(clave.getKeyID()).type(JOSEObjectType.JWT).build(), claims);
            jwt.sign(new ECDSASigner(clave));
            return jwt.serialize();
        } catch (JOSEException e) {
            throw new IllegalStateException("No se pudo firmar el token", e);
        }
    }

    @Override
    public Optional<TokenAcceso> verificar(String token) {
        try {
            SignedJWT jwt = SignedJWT.parse(token);
            if (!JWSAlgorithm.ES256.equals(jwt.getHeader().getAlgorithm())) {
                return Optional.empty();
            }
            ECKey clave = clavePublica(jwt.getHeader().getKeyID());
            if (clave == null || !jwt.verify(new ECDSAVerifier(clave))) {
                return Optional.empty();
            }
            JWTClaimsSet c = jwt.getJWTClaimsSet();
            Instant ahora = reloj.instant();
            if (!emisor.equals(c.getIssuer()) || c.getAudience() == null || !c.getAudience().contains(audiencia)
                    || c.getExpirationTime() == null || c.getIssueTime() == null
                    || c.getExpirationTime().toInstant().plusSeconds(TOLERANCIA_RELOJ_SEG).isBefore(ahora)
                    || c.getIssueTime().toInstant().minusSeconds(TOLERANCIA_RELOJ_SEG).isAfter(ahora)) {
                return Optional.empty();
            }
            String sid = c.getStringClaim("sid");
            List<String> permisos = c.getStringListClaim("perm");
            return Optional.of(new TokenAcceso(UUID.fromString(c.getSubject()), c.getLongClaim("org"),
                    Boolean.TRUE.equals(c.getBooleanClaim("plat")), sid == null ? null : UUID.fromString(sid),
                    permisos == null ? List.of() : permisos, c.getJWTID(),
                    c.getIssueTime().toInstant(), c.getExpirationTime().toInstant()));
        } catch (ParseException | JOSEException | IllegalArgumentException | NullPointerException e) {
            return Optional.empty();
        }
    }

    @Override
    public Map<String, Object> jwks() {
        List<Map<String, Object>> keys = new ArrayList<>();
        for (ClavePublica p : central.clavesPublicas()) {
            ECKey k = aJwk(p);
            if (k != null) {
                keys.add(k.toPublicJWK().toJSONObject());
            }
        }
        Map<String, Object> jwks = new LinkedHashMap<>();
        jwks.put("keys", keys);
        return jwks;
    }

    private ECKey claveDeFirma() {
        ECKey actual = firmante;
        if (actual != null) {
            return actual;
        }
        synchronized (this) {
            if (firmante == null) {
                Optional<ClaveFirma> activa = central.claveFirmaActiva();
                if (activa.isEmpty()) {
                    generarYGuardar();
                    activa = central.claveFirmaActiva();
                }
                try {
                    firmante = ECKey.parse(cifrado.descifrar(activa.orElseThrow().clavePrivadaCifrada()));
                } catch (ParseException e) {
                    throw new IllegalStateException("La clave de firma guardada no es un JWK válido", e);
                }
            }
            return firmante;
        }
    }

    private void generarYGuardar() {
        try {
            ECKey nueva = new ECKeyGenerator(Curve.P_256).keyID(UUID.randomUUID().toString())
                    .algorithm(JWSAlgorithm.ES256).generate();
            central.rotarClaveFirma(nueva.getKeyID(), "ES256", nueva.toPublicJWK().toJSONString(),
                    cifrado.cifrar(nueva.toJSONString()));
        } catch (JOSEException e) {
            throw new IllegalStateException("No se pudo generar la clave de firma", e);
        }
    }

    private ECKey clavePublica(String kid) {
        if (kid == null) {
            return null;
        }
        ECKey k = publicas.get(kid);
        if (k != null) {
            return k;
        }
        // Clave desconocida: se vuelve a leer la lista (pudo rotarse). Las revocadas no se aceptan.
        for (ClavePublica p : central.clavesPublicas()) {
            if (kid.equals(p.kid()) && !"revocada".equals(p.estado())) {
                ECKey leida = aJwk(p);
                if (leida != null) {
                    publicas.put(kid, leida);
                    return leida;
                }
            }
        }
        return null;
    }

    private static ECKey aJwk(ClavePublica p) {
        try {
            JWK jwk = JWK.parse(p.clavePublica());
            return jwk instanceof ECKey ec ? ec : null;
        } catch (ParseException e) {
            return null;
        }
    }
}

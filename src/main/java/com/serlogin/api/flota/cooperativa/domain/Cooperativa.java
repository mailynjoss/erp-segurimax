package com.serlogin.api.flota.cooperativa.domain;

import com.serlogin.api.flota.cooperativa.domain.exceptions.CooperativaInvalidException;
import com.serlogin.api.flota.shared.domain.validation.Textos;

/**
 * Una cooperativa cliente de SERLOGIN (Calceta, Chone, 15 de Abril…): es la organización (tenant) de la que
 * cuelgan sus agencias, vehículos y conductores. Solo lectura: la sincroniza SERLOGIN desde central, esta API
 * no la crea ni la modifica. orgId es el mismo de central.organizacion.
 */
public class Cooperativa {

    /** Estado de la organización en la réplica (registry.organizacion.estado). */
    public enum Estado {
        ACTIVA("activa"),
        SUSPENDIDA("suspendida"),
        BAJA("baja");

        private final String codigo;

        Estado(String codigo) {
            this.codigo = codigo;
        }

        public String codigo() {
            return codigo;
        }

        /** Convierte el texto de la base ('activa', 'suspendida', 'baja'). */
        public static Estado desdeCodigo(String codigo) {
            for (Estado e : values()) {
                if (e.codigo.equals(codigo)) {
                    return e;
                }
            }
            throw CooperativaInvalidException.estadoDesconocido(codigo);
        }
    }

    private final long orgId;
    private final String slug;
    private final String nombre;
    private final Estado estado;

    private Cooperativa(long orgId, String slug, String nombre, Estado estado) {
        if (orgId <= 0) {
            throw CooperativaInvalidException.invalidId(orgId);
        }
        String slugLimpio = Textos.opcional(slug);
        if (slugLimpio == null) {
            throw CooperativaInvalidException.requiredField("slug");
        }
        String nombreLimpio = Textos.opcional(nombre);
        if (nombreLimpio == null) {
            throw CooperativaInvalidException.requiredField("nombre");
        }
        if (estado == null) {
            throw CooperativaInvalidException.requiredField("estado");
        }
        this.orgId = orgId;
        this.slug = slugLimpio;
        this.nombre = nombreLimpio;
        this.estado = estado;
    }

    /** Reconstruye una cooperativa ya sincronizada (la usan los adaptadores de persistencia). */
    public static Cooperativa rehydrate(long orgId, String slug, String nombre, Estado estado) {
        return new Cooperativa(orgId, slug, nombre, estado);
    }

    public long getOrgId() {
        return orgId;
    }

    public String getSlug() {
        return slug;
    }

    public String getNombre() {
        return nombre;
    }

    public Estado getEstado() {
        return estado;
    }

    public boolean isActiva() {
        return estado == Estado.ACTIVA;
    }
}

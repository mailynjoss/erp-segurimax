package com.serlogin.api.archivo.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

import java.util.Locale;

/**
 * A qué registro se adjunta un archivo y qué permiso de CENTRAL hace falta para verlo y para adjuntar o quitar.
 * Los nombres coinciden con comun.archivo.entidad.
 */
public enum Entidad {
    ORDEN_TRABAJO("orden_trabajo", "inventario.ordenes:leer", "inventario.ordenes:actualizar"),
    COMPRA("compra", "inventario.compras:leer", "inventario.compras:crear"),
    VEHICULO("vehiculo", "flota.vehiculos:leer", "flota.vehiculos:actualizar");

    private final String codigo;
    private final String permisoLeer;
    private final String permisoEscribir;

    Entidad(String codigo, String permisoLeer, String permisoEscribir) {
        this.codigo = codigo;
        this.permisoLeer = permisoLeer;
        this.permisoEscribir = permisoEscribir;
    }

    public String codigo() {
        return codigo;
    }

    public String permisoLeer() {
        return permisoLeer;
    }

    public String permisoEscribir() {
        return permisoEscribir;
    }

    public static Entidad de(String codigo) {
        if (codigo != null) {
            String c = codigo.strip().toLowerCase(Locale.ROOT).replace('-', '_');
            for (Entidad e : values()) {
                if (e.codigo.equals(c)) {
                    return e;
                }
            }
        }
        throw new ValidationException("Solo se adjuntan archivos a orden_trabajo, compra o vehiculo");
    }
}

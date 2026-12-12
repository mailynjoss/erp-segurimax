package com.serlogin.api.flota.agencia.domain;

import com.serlogin.api.flota.agencia.domain.exceptions.AgenciaInvalidException;
import com.serlogin.api.flota.shared.domain.validation.Textos;

/**
 * Una agencia (sucursal) de la cooperativa. Inmutable: cada cambio devuelve una agencia nueva.
 * orgId es la cooperativa dueña y no cambia nunca.
 */
public class Agencia {

    private final Long agenciaId;
    private final long orgId;
    private final String nombre;
    private final String direccion;
    private final String ciudad;
    private final String provincia;
    private final Double lat;
    private final Double lon;
    private final boolean activo;

    private Agencia(Long agenciaId, long orgId, String nombre, String direccion, String ciudad,
                    String provincia, Double lat, Double lon, boolean activo) {
        if (agenciaId != null && agenciaId <= 0) {
            throw AgenciaInvalidException.invalidId("agenciaId", agenciaId);
        }
        if (orgId <= 0) {
            throw AgenciaInvalidException.invalidId("orgId", orgId);
        }
        // El nombre es lo único obligatorio (flota.agencia.nombre NOT NULL); se limpia una sola vez.
        String nombreLimpio = Textos.opcional(nombre);
        if (nombreLimpio == null) {
            throw AgenciaInvalidException.requiredField("nombre");
        }
        // Las coordenadas van juntas y dentro de su rango. Se pregunta "está dentro", no "está fuera",
        // para que NaN también se rechace (con NaN, toda comparación da falso).
        if ((lat == null) != (lon == null)) {
            throw AgenciaInvalidException.coordenadasIncompletas();
        }
        if (lat != null && !(lat >= -90 && lat <= 90)) {
            throw AgenciaInvalidException.latitudFueraDeRango(lat);
        }
        if (lon != null && !(lon >= -180 && lon <= 180)) {
            throw AgenciaInvalidException.longitudFueraDeRango(lon);
        }

        this.agenciaId = agenciaId;
        this.orgId = orgId;
        this.nombre = nombreLimpio;
        this.direccion = Textos.opcional(direccion);
        this.ciudad = Textos.opcional(ciudad);
        this.provincia = Textos.opcional(provincia);
        this.lat = lat;
        this.lon = lon;
        this.activo = activo;
    }

    /** Una agencia nueva nace activa y sin id (lo genera la base). */
    public static Agencia registrar(long orgId, String nombre, String direccion, String ciudad,
                                    String provincia, Double lat, Double lon) {
        return new Agencia(null, orgId, nombre, direccion, ciudad, provincia, lat, lon, true);
    }

    /** Reconstruye una agencia ya guardada (la usan los adaptadores de persistencia). */
    public static Agencia rehydrate(Long agenciaId, long orgId, String nombre, String direccion, String ciudad,
                                    String provincia, Double lat, Double lon, boolean activo) {
        return new Agencia(agenciaId, orgId, nombre, direccion, ciudad, provincia, lat, lon, activo);
    }

    public Agencia conId(Long nuevoId) {
        return rehydrate(nuevoId, orgId, nombre, direccion, ciudad, provincia, lat, lon, activo);
    }

    /** Cambia los datos descriptivos; la cooperativa y el estado se conservan. */
    public Agencia actualizarDatos(String nombre, String direccion, String ciudad, String provincia,
                                   Double lat, Double lon) {
        return rehydrate(agenciaId, orgId, nombre, direccion, ciudad, provincia, lat, lon, activo);
    }

    public Agencia activate() {
        if (activo) {
            throw AgenciaInvalidException.alreadyActive();
        }
        return rehydrate(agenciaId, orgId, nombre, direccion, ciudad, provincia, lat, lon, true);
    }

    public Agencia deactivate() {
        if (!activo) {
            throw AgenciaInvalidException.notActive();
        }
        return rehydrate(agenciaId, orgId, nombre, direccion, ciudad, provincia, lat, lon, false);
    }

    public Long getAgenciaId() {
        return agenciaId;
    }

    public long getOrgId() {
        return orgId;
    }

    public String getNombre() {
        return nombre;
    }

    public String getDireccion() {
        return direccion;
    }

    public String getCiudad() {
        return ciudad;
    }

    public String getProvincia() {
        return provincia;
    }

    public Double getLat() {
        return lat;
    }

    public Double getLon() {
        return lon;
    }

    public boolean isActivo() {
        return activo;
    }
}

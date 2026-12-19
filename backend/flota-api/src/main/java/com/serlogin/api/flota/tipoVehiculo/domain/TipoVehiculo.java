package com.serlogin.api.flota.tipoVehiculo.domain;

import com.serlogin.api.flota.shared.domain.catalog.vehiculo.CategoriaVehiculo;
import com.serlogin.api.flota.tipoVehiculo.domain.exceptions.TipoVehiculoInvalidException;

import java.util.Locale;

public class TipoVehiculo {
    private final Long tipoVehiculoId;
    private final String codigo;
    private  final String nombre;
    private final CategoriaVehiculo categoria;
    private final boolean activo;

    private TipoVehiculo (
            Long tipoVehiculoId,
            String codigo,
            String nombre,
            CategoriaVehiculo categoria,
            boolean activo
    ){
        if(tipoVehiculoId != null && tipoVehiculoId <= 0){
            throw TipoVehiculoInvalidException.invalidId(tipoVehiculoId);
        }
        if(codigo == null){
            throw TipoVehiculoInvalidException.requiredField("codigo");
        }
        if(codigo.isBlank()){
            throw TipoVehiculoInvalidException.emptyField("codigo");
        }
        if(nombre == null){
            throw TipoVehiculoInvalidException.requiredField("nombre");
        }
        if(nombre.isBlank()){
            throw TipoVehiculoInvalidException.emptyField("nombre");
        }
        if(categoria == null){
            throw TipoVehiculoInvalidException.requiredField("categoria");
        }

        this.tipoVehiculoId = tipoVehiculoId;
        // El catálogo oficial guarda los códigos en minúscula ('moto', 'auto'…): es el contrato con la base.
        this.codigo = codigo.trim().toLowerCase(Locale.ROOT);
        this.nombre = nombre.trim();
        this.categoria = categoria;
        this.activo = activo;
    }

    public static TipoVehiculo create(
            String codigo,
            String nombre,
            CategoriaVehiculo categoria
    ) {
        return new TipoVehiculo(
                null,
                codigo,
                nombre,
                categoria,
                true
        );

    }

    public static TipoVehiculo rehydrate(
            Long tipoVehiculoId,
            String codigo,
            String nombre,
            CategoriaVehiculo categoria,
            boolean activo
    ){
        return new TipoVehiculo(
               tipoVehiculoId,
                codigo,
                nombre,
                categoria,
                activo
        );
    }

    public TipoVehiculo activate(){
        if(activo){
            throw  TipoVehiculoInvalidException.alreadyActive();
        }
        return rehydrate(tipoVehiculoId, codigo, nombre, categoria, true);
    }

    public TipoVehiculo deactivate(){
        if(!activo){
            throw TipoVehiculoInvalidException.notActive();
        }
        return rehydrate(tipoVehiculoId, codigo, nombre, categoria, false);
    }

    public Long getTipoVehiculoId() {
        return tipoVehiculoId;
    }

    public String getCodigo() {
        return codigo;
    }

    public String getNombre() {
        return nombre;
    }

    public CategoriaVehiculo getCategoria() {
        return categoria;
    }

    public boolean isActive() {
        return activo;
    }
}

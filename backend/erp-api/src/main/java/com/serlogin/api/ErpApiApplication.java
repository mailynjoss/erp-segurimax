package com.serlogin.api;

import com.serlogin.api.flota.FlotaApiApplication;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.SpringBootConfiguration;
import org.springframework.boot.autoconfigure.AutoConfigurationExcludeFilter;
import org.springframework.boot.autoconfigure.EnableAutoConfiguration;
import org.springframework.boot.context.TypeExcludeFilter;
import org.springframework.context.annotation.ComponentScan;
import org.springframework.context.annotation.FilterType;

/**
 * Motor del ERP. Reúne en una sola aplicación los módulos de la Fase 1: acceso (login y tokens contra
 * serlogin_central), flota (los dominios de flota-api, compilados desde su carpeta), inventario y compras,
 * órdenes de trabajo y archivos. Toda la lógica de negocio que guarda la base (triggers, funciones, RLS) se usa,
 * no se reimplementa.
 * <p>
 * Es @SpringBootApplication por partes para dejar fuera la clase de arranque de flota-api: si se escanea, registra
 * por segunda vez sus repositorios JPA.
 */
@SpringBootConfiguration
@EnableAutoConfiguration
@ComponentScan(basePackages = "com.serlogin.api", excludeFilters = {
        @ComponentScan.Filter(type = FilterType.CUSTOM, classes = TypeExcludeFilter.class),
        @ComponentScan.Filter(type = FilterType.CUSTOM, classes = AutoConfigurationExcludeFilter.class),
        @ComponentScan.Filter(type = FilterType.ASSIGNABLE_TYPE, classes = FlotaApiApplication.class)})
public class ErpApiApplication {

    public static void main(String[] args) {
        SpringApplication.run(ErpApiApplication.class, args);
    }
}

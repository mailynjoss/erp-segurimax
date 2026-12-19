package com.serlogin.api.inventario.infrastructure.config;

import com.serlogin.api.inventario.application.InventarioService;
import com.serlogin.api.inventario.application.out.InventarioRepositoryPort;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class InventarioBeanConfig {

    @Bean
    public InventarioService inventarioService(InventarioRepositoryPort repo) {
        return new InventarioService(repo);
    }
}

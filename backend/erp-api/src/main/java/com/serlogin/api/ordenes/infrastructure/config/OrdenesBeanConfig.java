package com.serlogin.api.ordenes.infrastructure.config;

import com.serlogin.api.ordenes.application.OrdenesService;
import com.serlogin.api.ordenes.application.out.OrdenesRepositoryPort;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class OrdenesBeanConfig {

    @Bean
    public OrdenesService ordenesService(OrdenesRepositoryPort repo) {
        return new OrdenesService(repo);
    }
}

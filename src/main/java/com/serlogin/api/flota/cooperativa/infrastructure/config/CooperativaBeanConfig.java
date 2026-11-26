package com.serlogin.api.flota.cooperativa.infrastructure.config;

import com.serlogin.api.flota.cooperativa.application.CooperativaService;
import com.serlogin.api.flota.cooperativa.application.in.ConsultCooperativaUseCase;
import com.serlogin.api.flota.cooperativa.application.out.CooperativaRepositoryPort;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class CooperativaBeanConfig {

    @Bean
    public ConsultCooperativaUseCase consultCooperativaUseCase(CooperativaRepositoryPort cooperativas) {
        return new CooperativaService(cooperativas);
    }
}

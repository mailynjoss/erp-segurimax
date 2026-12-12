package com.serlogin.api.flota.agencia.infrastructure.config;

import com.serlogin.api.flota.agencia.application.AgenciaService;
import com.serlogin.api.flota.agencia.application.in.ManageAgenciaUseCase;
import com.serlogin.api.flota.agencia.application.out.AgenciaRepositoryPort;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class AgenciaBeanConfig {

    @Bean
    public ManageAgenciaUseCase manageAgenciaUseCase(AgenciaRepositoryPort agencias) {
        return new AgenciaService(agencias);
    }
}

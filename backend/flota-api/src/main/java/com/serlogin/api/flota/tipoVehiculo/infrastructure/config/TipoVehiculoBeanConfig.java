package com.serlogin.api.flota.tipoVehiculo.infrastructure.config;

import com.serlogin.api.flota.tipoVehiculo.application.TipoVehiculoService;
import com.serlogin.api.flota.tipoVehiculo.application.in.ManageTipoVehiculoUseCase;
import com.serlogin.api.flota.tipoVehiculo.application.out.TipoVehiculoRepositoryPort;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class TipoVehiculoBeanConfig {

    @Bean
    public ManageTipoVehiculoUseCase manageTipoVehiculoUseCase(TipoVehiculoRepositoryPort repositoryPort) {
        return new TipoVehiculoService(repositoryPort);
    }
}

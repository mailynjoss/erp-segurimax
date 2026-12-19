package com.serlogin.api.flota.trasladoVehiculo.infrastructure.config;

import com.serlogin.api.flota.trasladoVehiculo.application.TrasladoVehiculoService;
import com.serlogin.api.flota.trasladoVehiculo.application.in.ManageTrasladoVehiculoUseCase;
import com.serlogin.api.flota.trasladoVehiculo.application.out.TrasladoVehiculoRepositoryPort;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import java.time.Clock;

@Configuration
public class TrasladoVehiculoBeanConfig {

    @Bean
    public ManageTrasladoVehiculoUseCase manageTrasladoVehiculoUseCase(TrasladoVehiculoRepositoryPort traslados,
                                                                       Clock reloj) {
        return new TrasladoVehiculoService(traslados, reloj);
    }
}

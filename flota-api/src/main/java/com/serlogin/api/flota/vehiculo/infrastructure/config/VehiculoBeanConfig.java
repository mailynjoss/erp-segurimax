package com.serlogin.api.flota.vehiculo.infrastructure.config;

import com.serlogin.api.flota.tipoVehiculo.application.out.TipoVehiculoRepositoryPort;
import com.serlogin.api.flota.vehiculo.application.VehiculoService;
import com.serlogin.api.flota.vehiculo.application.in.ManageVehiculoUseCase;
import com.serlogin.api.flota.vehiculo.application.out.VehiculoRepositoryPort;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import java.time.Clock;

@Configuration
public class VehiculoBeanConfig {

    @Bean
    public ManageVehiculoUseCase manageVehiculoUseCase(VehiculoRepositoryPort vehiculos,
                                                       TipoVehiculoRepositoryPort tipos,
                                                       Clock reloj) {
        return new VehiculoService(vehiculos, tipos, reloj);
    }
}

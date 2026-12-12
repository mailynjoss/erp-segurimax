package com.serlogin.api.flota.shared.infrastructure.config;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import java.time.Clock;

@Configuration
public class RelojBeanConfig {

    /** El reloj se inyecta para poder fijarlo en las pruebas (p. ej. la fecha de una baja). */
    @Bean
    public Clock reloj() {
        return Clock.systemUTC();
    }
}

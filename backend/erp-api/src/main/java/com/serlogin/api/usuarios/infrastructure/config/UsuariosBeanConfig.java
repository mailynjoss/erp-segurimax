package com.serlogin.api.usuarios.infrastructure.config;

import com.serlogin.api.acceso.application.out.ContrasenaPort;
import com.serlogin.api.acceso.application.out.ReplicaCentralPort;
import com.serlogin.api.acceso.application.out.ReplicaRegistryPort;
import com.serlogin.api.usuarios.application.UsuariosService;
import com.serlogin.api.usuarios.application.out.UsuariosCentralPort;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

@Configuration
public class UsuariosBeanConfig {

    @Bean
    public UsuariosService usuariosService(UsuariosCentralPort central, ContrasenaPort contrasenas,
                                           ReplicaCentralPort replicaCentral, ReplicaRegistryPort replicaRegistry) {
        return new UsuariosService(central, contrasenas, replicaCentral, replicaRegistry);
    }
}

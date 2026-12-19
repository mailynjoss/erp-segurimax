package com.serlogin.api.acceso.infrastructure.config;

import com.serlogin.api.acceso.application.AccesoService;
import com.serlogin.api.acceso.application.out.ContrasenaPort;
import com.serlogin.api.acceso.application.out.FirmaTokensPort;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort;
import com.serlogin.api.acceso.application.out.ReplicaCentralPort;
import com.serlogin.api.acceso.application.out.ReplicaRegistryPort;
import com.serlogin.api.acceso.infrastructure.cripto.CifradoAes;
import com.serlogin.api.acceso.infrastructure.cripto.FirmaJwtAdapter;
import com.serlogin.api.acceso.infrastructure.web.AutenticacionFilter;
import com.serlogin.api.acceso.infrastructure.web.PermisoInterceptor;
import com.serlogin.api.acceso.infrastructure.web.ReglasDePermiso;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.web.servlet.FilterRegistrationBean;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.servlet.config.annotation.InterceptorRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

import java.time.Clock;

@Configuration
public class AccesoBeanConfig implements WebMvcConfigurer {

    @Bean
    public CifradoAes cifradoAes(@Value("${acceso.clave-cifrado:}") String clave) {
        return new CifradoAes(clave);
    }

    @Bean
    public FirmaTokensPort firmaTokens(IdentidadCentralPort central, CifradoAes cifrado, Clock reloj,
                                       @Value("${acceso.emisor}") String emisor,
                                       @Value("${acceso.aplicacion}") String aplicacion) {
        return new FirmaJwtAdapter(central, cifrado, emisor, aplicacion, reloj);
    }

    @Bean
    public AccesoService accesoService(IdentidadCentralPort central, ContrasenaPort contrasenas, FirmaTokensPort firma,
                                       ReplicaCentralPort replicaCentral, ReplicaRegistryPort replicaRegistry,
                                       @Value("${acceso.aplicacion}") String aplicacion, Clock reloj) {
        return new AccesoService(central, contrasenas, firma, replicaCentral, replicaRegistry, aplicacion, reloj);
    }

    @Bean
    public FilterRegistrationBean<AutenticacionFilter> autenticacionFilter(AccesoService acceso) {
        FilterRegistrationBean<AutenticacionFilter> r = new FilterRegistrationBean<>(new AutenticacionFilter(acceso));
        r.addUrlPatterns("/api/*");
        r.setOrder(10);
        return r;
    }

    @Override
    public void addInterceptors(InterceptorRegistry registry) {
        registry.addInterceptor(new PermisoInterceptor(ReglasDePermiso.fase1())).addPathPatterns("/api/**");
    }
}

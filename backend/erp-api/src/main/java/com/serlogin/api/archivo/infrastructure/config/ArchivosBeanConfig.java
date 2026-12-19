package com.serlogin.api.archivo.infrastructure.config;

import com.serlogin.api.archivo.application.ArchivosService;
import com.serlogin.api.archivo.application.out.AlmacenPort;
import com.serlogin.api.archivo.application.out.ArchivosRepositoryPort;
import com.serlogin.api.archivo.infrastructure.disco.AlmacenEnDisco;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import java.nio.file.Path;

@Configuration
public class ArchivosBeanConfig {

    @Bean
    public AlmacenPort almacenArchivos(@Value("${archivos.directorio}") String directorio) {
        return new AlmacenEnDisco(Path.of(directorio));
    }

    @Bean
    public ArchivosService archivosService(ArchivosRepositoryPort repo, AlmacenPort almacen,
                                           @Value("${archivos.max-bytes:10485760}") long maxBytes) {
        return new ArchivosService(repo, almacen, maxBytes);
    }
}

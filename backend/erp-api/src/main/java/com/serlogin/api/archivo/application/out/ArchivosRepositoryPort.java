package com.serlogin.api.archivo.application.out;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.archivo.domain.Entidad;

import java.time.Instant;
import java.util.List;
import java.util.Optional;

/** comun.archivo y el registro al que se adjunta (siempre dentro de lo que el contexto puede ver). */
public interface ArchivosRepositoryPort {

    /** Organización y estado del registro si quien llama lo ve; vacío si no existe o no lo ve. */
    Optional<Registro> registro(Contexto c, Entidad entidad, long id);

    record Registro(long orgId, boolean editable) {
    }

    long guardar(Contexto c, long orgId, Entidad entidad, long entidadId, String clave, String nombre, String mime,
                 long bytes);

    /** Marca el PDF como el acta de la orden (orden_trabajo.acta_archivo_id). */
    void marcarActa(Contexto c, long ordenId, long archivoId);

    List<Archivo> listar(Contexto c, Entidad entidad, long entidadId);

    Optional<Archivo> archivo(Contexto c, long archivoId);

    void borrar(Contexto c, long archivoId);

    record Archivo(long id, long orgId, String entidad, long entidadId, String clave, String nombre, String mime,
                   long bytes, Long subidoPor, Instant subidoEn) {
    }
}

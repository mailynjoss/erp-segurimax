package com.serlogin.api.archivo.application;

import com.serlogin.api.archivo.application.out.AlmacenPort;
import com.serlogin.api.archivo.application.out.ArchivosRepositoryPort;
import com.serlogin.api.archivo.application.out.ArchivosRepositoryPort.Archivo;
import com.serlogin.api.archivo.application.out.ArchivosRepositoryPort.Registro;
import com.serlogin.api.archivo.domain.Entidad;
import com.serlogin.api.archivo.domain.NombreArchivo;
import com.serlogin.api.archivo.domain.TipoContenido;
import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.ConflictException;
import com.serlogin.api.flota.shared.domain.exceptions.ForbiddenException;
import com.serlogin.api.flota.shared.domain.exceptions.NotFoundException;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;

import java.io.InputStream;
import java.util.List;
import java.util.Set;

/**
 * Fotos y anexos (ítem 1.6). Cada archivo pertenece a un registro (orden, compra o moto) y hereda su organización y sus
 * permisos: quien no ve el registro no ve sus archivos. Sobre una orden cerrada o anulada ya no se agregan ni se quitan.
 */
public class ArchivosService {

    private final ArchivosRepositoryPort repo;
    private final AlmacenPort almacen;
    private final long maxBytes;

    public ArchivosService(ArchivosRepositoryPort repo, AlmacenPort almacen, long maxBytes) {
        this.repo = repo;
        this.almacen = almacen;
        this.maxBytes = maxBytes;
    }

    /** Quién actúa y qué permisos de CENTRAL tiene. */
    public record Actor(Contexto contexto, Set<String> permisos) {
        void exigir(String permiso) {
            if (!permisos.contains(permiso)) {
                throw new ForbiddenException("Su rol no tiene el permiso " + permiso);
            }
        }
    }

    public Archivo subir(Actor a, String entidadCodigo, long entidadId, String nombreOriginal, byte[] contenido,
                         boolean esActa) {
        Entidad entidad = Entidad.de(entidadCodigo);
        a.exigir(entidad.permisoEscribir());
        if (contenido == null || contenido.length == 0) {
            throw new ValidationException("El archivo está vacío");
        }
        if (contenido.length > maxBytes) {
            throw new ValidationException("El archivo supera el máximo de " + (maxBytes / (1024 * 1024)) + " MB");
        }
        TipoContenido tipo = TipoContenido.detectar(contenido);
        if (esActa && (entidad != Entidad.ORDEN_TRABAJO || tipo != TipoContenido.PDF)) {
            throw new ValidationException("El acta es un PDF de una orden de trabajo");
        }
        Registro r = editable(a, entidad, entidadId);
        String clave = almacen.guardar(r.orgId(), entidad.codigo(), tipo.extension(), contenido);
        try {
            long id = repo.guardar(a.contexto(), r.orgId(), entidad, entidadId, clave,
                    NombreArchivo.limpiar(nombreOriginal, tipo), tipo.mime(), contenido.length);
            if (esActa) {
                repo.marcarActa(a.contexto(), entidadId, id);
            }
            return repo.archivo(a.contexto(), id).orElseThrow();
        } catch (RuntimeException e) {
            almacen.borrar(clave);   // sin fila en la base, el archivo en disco no sirve
            throw e;
        }
    }

    public List<Archivo> listar(Actor a, String entidadCodigo, long entidadId) {
        Entidad entidad = Entidad.de(entidadCodigo);
        a.exigir(entidad.permisoLeer());
        registro(a, entidad, entidadId);
        return repo.listar(a.contexto(), entidad, entidadId);
    }

    public record Descarga(Archivo archivo, InputStream contenido) {
    }

    public Descarga descargar(Actor a, long archivoId) {
        Archivo archivo = repo.archivo(a.contexto(), archivoId)
                .orElseThrow(() -> new NotFoundException("No existe el archivo " + archivoId));
        Entidad entidad = Entidad.de(archivo.entidad());
        a.exigir(entidad.permisoLeer());
        registro(a, entidad, archivo.entidadId());
        return new Descarga(archivo, almacen.abrir(archivo.clave()));
    }

    public void borrar(Actor a, long archivoId) {
        Archivo archivo = repo.archivo(a.contexto(), archivoId)
                .orElseThrow(() -> new NotFoundException("No existe el archivo " + archivoId));
        Entidad entidad = Entidad.de(archivo.entidad());
        a.exigir(entidad.permisoEscribir());
        editable(a, entidad, archivo.entidadId());
        repo.borrar(a.contexto(), archivoId);
        almacen.borrar(archivo.clave());
    }

    private Registro registro(Actor a, Entidad entidad, long id) {
        return repo.registro(a.contexto(), entidad, id)
                .orElseThrow(() -> new NotFoundException("No existe " + entidad.codigo() + " " + id));
    }

    private Registro editable(Actor a, Entidad entidad, long id) {
        Registro r = registro(a, entidad, id);
        if (!r.editable()) {
            throw new ConflictException("El registro ya está cerrado o anulado: sus archivos no se cambian");
        }
        return r;
    }
}

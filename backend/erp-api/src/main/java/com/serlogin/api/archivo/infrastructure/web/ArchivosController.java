package com.serlogin.api.archivo.infrastructure.web;

import com.serlogin.api.acceso.domain.UsuarioAutenticado;
import com.serlogin.api.acceso.infrastructure.web.ContextoTokenResolver;
import com.serlogin.api.archivo.application.ArchivosService;
import com.serlogin.api.archivo.application.ArchivosService.Actor;
import com.serlogin.api.archivo.application.ArchivosService.Descarga;
import com.serlogin.api.archivo.application.out.ArchivosRepositoryPort.Archivo;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.core.io.InputStreamResource;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.List;

/**
 * Fotos y anexos. POST multipart con el campo "archivo"; la entidad va en la ruta (orden_trabajo, compra, vehiculo).
 * El permiso depende de la entidad, por eso lo revisa el servicio y no ReglasDePermiso.
 */
@RestController
@RequestMapping("/api/archivos")
public class ArchivosController {

    private final ArchivosService archivos;

    public ArchivosController(ArchivosService archivos) {
        this.archivos = archivos;
    }

    private static Actor actor(HttpServletRequest r) {
        UsuarioAutenticado u = ContextoTokenResolver.usuario(r);
        return new Actor(ContextoTokenResolver.contexto(r), u.permisos());
    }

    public record ArchivoResponse(long id, String entidad, long entidadId, String nombre, String mime, long bytes,
                                  Instant subidoEn, String url) {
        static ArchivoResponse de(Archivo a) {
            return new ArchivoResponse(a.id(), a.entidad(), a.entidadId(), a.nombre(), a.mime(), a.bytes(), a.subidoEn(),
                    "/api/archivos/" + a.id());
        }
    }

    @PostMapping(path = "/{entidad}/{entidadId}", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    @ResponseStatus(HttpStatus.CREATED)
    public ArchivoResponse subir(@PathVariable String entidad, @PathVariable long entidadId,
                                 @RequestParam("archivo") MultipartFile archivo,
                                 @RequestParam(defaultValue = "false") boolean acta,
                                 HttpServletRequest r) throws IOException {
        return ArchivoResponse.de(archivos.subir(actor(r), entidad, entidadId, archivo.getOriginalFilename(),
                archivo.getBytes(), acta));
    }

    @GetMapping("/{entidad}/{entidadId}")
    public List<ArchivoResponse> listar(@PathVariable String entidad, @PathVariable long entidadId, HttpServletRequest r) {
        return archivos.listar(actor(r), entidad, entidadId).stream().map(ArchivoResponse::de).toList();
    }

    @GetMapping("/{id}")
    public ResponseEntity<InputStreamResource> descargar(@PathVariable long id,
                                                         @RequestParam(defaultValue = "false") boolean descargar,
                                                         HttpServletRequest r) {
        Descarga d = archivos.descargar(actor(r), id);
        ContentDisposition disposicion = (descargar ? ContentDisposition.attachment() : ContentDisposition.inline())
                .filename(d.archivo().nombre(), StandardCharsets.UTF_8).build();
        return ResponseEntity.ok()
                .contentType(MediaType.parseMediaType(d.archivo().mime()))
                .contentLength(d.archivo().bytes())
                .header(HttpHeaders.CONTENT_DISPOSITION, disposicion.toString())
                .header("X-Content-Type-Options", "nosniff")
                .body(new InputStreamResource(d.contenido()));
    }

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void borrar(@PathVariable long id, HttpServletRequest r) {
        archivos.borrar(actor(r), id);
    }
}

package com.serlogin.api.acceso.infrastructure.web;

import com.serlogin.api.acceso.application.AccesoService;
import com.serlogin.api.acceso.application.out.IdentidadCentralPort.DatosCuenta;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;
import java.util.UUID;

/** Quién soy: la web y la app lo usan para mostrar el nombre y decidir qué menús enseñar. */
@RestController
public class MeController {

    private final AccesoService acceso;

    public MeController(AccesoService acceso) {
        this.acceso = acceso;
    }

    public record MeResponse(UUID uuid, String nombres, String email, long orgId, String orgSlug, String orgNombre,
                             boolean plataforma, List<String> permisos) {
    }

    @GetMapping("/api/me")
    public MeResponse me(HttpServletRequest request) {
        DatosCuenta d = acceso.yo(ContextoTokenResolver.usuario(request));
        return new MeResponse(d.uuid(), d.nombres(), d.email(), d.orgId(), d.orgSlug(), d.orgNombre(), d.plataforma(),
                d.permisos().stream().sorted().toList());
    }
}

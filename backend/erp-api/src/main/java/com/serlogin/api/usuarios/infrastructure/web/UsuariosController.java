package com.serlogin.api.usuarios.infrastructure.web;

import com.serlogin.api.acceso.infrastructure.web.ContextoTokenResolver;
import com.serlogin.api.usuarios.application.UsuariosService;
import com.serlogin.api.usuarios.application.out.UsuariosCentralPort.Cuenta;
import com.serlogin.api.usuarios.application.out.UsuariosCentralPort.Rol;
import com.serlogin.api.usuarios.domain.NuevaCuenta;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/** Usuarios y roles. Lo usa SERLOGIN; orgId indica de qué organización (cooperativa o la propia). */
@RestController
public class UsuariosController {

    private final UsuariosService usuarios;

    public UsuariosController(UsuariosService usuarios) {
        this.usuarios = usuarios;
    }

    @GetMapping("/api/usuarios")
    public List<Cuenta> listar(@RequestParam(required = false) Long orgId, HttpServletRequest r) {
        return usuarios.cuentas(ContextoTokenResolver.contexto(r), orgId);
    }

    @GetMapping("/api/usuarios/{id}")
    public Cuenta ver(@PathVariable long id, HttpServletRequest r) {
        return usuarios.cuenta(ContextoTokenResolver.contexto(r), id);
    }

    @GetMapping("/api/roles")
    public List<Rol> roles(@RequestParam(required = false) Long orgId, HttpServletRequest r) {
        return usuarios.roles(ContextoTokenResolver.contexto(r), orgId);
    }

    public record CrearRequest(Long orgId, String tipoDocumento, String documento, String nombres, String email,
                               List<Long> roles, String claveTemporal) {
    }

    @PostMapping("/api/usuarios")
    @ResponseStatus(HttpStatus.CREATED)
    public UsuariosService.Alta crear(@RequestBody CrearRequest b, HttpServletRequest r) {
        return usuarios.crear(ContextoTokenResolver.contexto(r), b.orgId(), new NuevaCuenta(b.tipoDocumento(),
                b.documento(), b.nombres(), b.email(), b.roles(), b.claveTemporal()));
    }

    public record RolesRequest(List<Long> roles) {
    }

    @PutMapping("/api/usuarios/{id}/roles")
    public Cuenta cambiarRoles(@PathVariable long id, @RequestBody RolesRequest b, HttpServletRequest r) {
        return usuarios.cambiarRoles(ContextoTokenResolver.contexto(r), id, b.roles());
    }

    @PostMapping("/api/usuarios/{id}/activar")
    public Cuenta activar(@PathVariable long id, HttpServletRequest r) {
        return usuarios.activar(ContextoTokenResolver.contexto(r), id, true);
    }

    @PostMapping("/api/usuarios/{id}/desactivar")
    public Cuenta desactivar(@PathVariable long id, HttpServletRequest r) {
        return usuarios.activar(ContextoTokenResolver.contexto(r), id, false);
    }
}

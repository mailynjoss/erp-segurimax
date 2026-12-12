package com.serlogin.api.flota.tipoVehiculo.infrastructure.web;

import com.serlogin.api.flota.tipoVehiculo.application.in.ManageTipoVehiculoUseCase;
import com.serlogin.api.flota.tipoVehiculo.infrastructure.web.dto.TipoVehiculoResponse;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Catálogo global: lo leen todas las cooperativas y no depende del contexto. Solo lectura: escribir el catálogo
 * es de SERLOGIN y el puerto aún no recibe el contexto de plataforma, así que no hay POST ni PATCH.
 */
@RestController
@RequestMapping("/api/flota/tipo-vehiculo")
public class TipoVehiculoController {

    private final ManageTipoVehiculoUseCase useCase;

    public TipoVehiculoController(ManageTipoVehiculoUseCase useCase) {
        this.useCase = useCase;
    }

    @GetMapping
    public List<TipoVehiculoResponse> findAll() {
        return useCase.findAll().stream().map(TipoVehiculoResponse::fromDomain).toList();
    }

    @GetMapping("/{id}")
    public TipoVehiculoResponse getById(@PathVariable Long id) {
        return TipoVehiculoResponse.fromDomain(useCase.getById(id));
    }
}

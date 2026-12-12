package com.serlogin.api.flota.cooperativa.infrastructure.web.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;

/** Lo que recibe el alta: los datos de la cooperativa que ya nació en central (el id es su org_id allá). */
public record CooperativaRequest(
        @NotNull @Positive Long id,
        @NotBlank String slug,
        @NotBlank String nombre
) {
}

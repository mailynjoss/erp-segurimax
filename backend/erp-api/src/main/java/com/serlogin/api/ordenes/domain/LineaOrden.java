package com.serlogin.api.ordenes.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.flota.shared.domain.validation.Textos;

import java.math.BigDecimal;
import java.util.Locale;
import java.util.Set;

/**
 * Lo que se hizo o se usó en la orden: un repuesto (producto de inventario, se descuenta de la maleta al cerrar y su
 * costo lo pone la base), un servicio o mano de obra (texto libre, con costo opcional). Igual que ck_ot_detalle_contenido.
 */
public record LineaOrden(String tipo, Long productoId, String descripcion, BigDecimal cantidad, BigDecimal costo) {

    public static final Set<String> TIPOS = Set.of("producto", "servicio", "mano_obra");

    public LineaOrden {
        tipo = tipo == null ? null : tipo.strip().toLowerCase(Locale.ROOT);
        if (tipo == null || !TIPOS.contains(tipo)) {
            throw new ValidationException("El tipo de línea debe ser producto, servicio o mano_obra");
        }
        descripcion = Textos.opcional(descripcion);
        if (tipo.equals("producto")) {
            if (productoId == null) {
                throw ValidationException.required("producto");
            }
            if (costo != null) {
                throw new ValidationException("El costo de un repuesto lo calcula el sistema al cerrar la orden");
            }
        } else {
            if (productoId != null) {
                throw new ValidationException("Un servicio o mano de obra no lleva producto");
            }
            if (descripcion == null) {
                throw ValidationException.required("descripción");
            }
        }
        cantidad = cantidad == null ? BigDecimal.ONE : cantidad;
        if (cantidad.signum() <= 0) {
            throw new ValidationException("La cantidad debe ser mayor que cero");
        }
        costo = costo == null ? BigDecimal.ZERO : costo;
        if (costo.signum() < 0) {
            throw new ValidationException("El costo no puede ser negativo");
        }
    }
}

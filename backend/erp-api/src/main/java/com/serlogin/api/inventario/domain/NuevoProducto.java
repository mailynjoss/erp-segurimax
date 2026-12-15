package com.serlogin.api.inventario.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.flota.shared.domain.validation.Textos;

import java.math.BigDecimal;
import java.util.Locale;
import java.util.Set;

/**
 * Datos de un producto (repuesto, herramienta o servicio) al crearlo o modificarlo. El código se guarda sin espacios en
 * los extremos y en mayúsculas, para que "acE-1" y "ACE-1" no sean dos productos. Los costos no se escriben: los
 * mantiene la base con cada ingreso.
 */
public record NuevoProducto(String codigo, String nombre, String tipo, Long categoriaId, Long marcaId, String referencia,
                            String unidadMedida, BigDecimal tarifaIva, BigDecimal precioVenta, BigDecimal stockMin,
                            BigDecimal stockMax) {

    public static final Set<String> TIPOS = Set.of("inventario", "servicio");
    public static final Set<String> UNIDADES = Set.of("unidad", "par", "juego", "litro", "galon", "kilogramo", "metro");

    public NuevoProducto {
        codigo = Textos.opcional(codigo);
        nombre = Textos.opcional(nombre);
        referencia = Textos.opcional(referencia);
        if (codigo == null) {
            throw ValidationException.required("código");
        }
        codigo = codigo.toUpperCase(Locale.ROOT);
        if (nombre == null) {
            throw ValidationException.required("nombre");
        }
        tipo = tipo == null ? "inventario" : tipo.strip().toLowerCase(Locale.ROOT);
        if (!TIPOS.contains(tipo)) {
            throw new ValidationException("El tipo de producto debe ser inventario o servicio");
        }
        unidadMedida = unidadMedida == null ? "unidad" : unidadMedida.strip().toLowerCase(Locale.ROOT);
        if (!UNIDADES.contains(unidadMedida)) {
            throw new ValidationException("Unidad de medida no válida: " + unidadMedida + ". Use una de " + UNIDADES);
        }
        tarifaIva = tarifaIva == null ? new BigDecimal("15.00") : tarifaIva;
        if (tarifaIva.signum() < 0 || tarifaIva.compareTo(new BigDecimal("100")) > 0) {
            throw new ValidationException("La tarifa de IVA debe estar entre 0 y 100");
        }
        if (precioVenta != null && precioVenta.signum() < 0) {
            throw new ValidationException("El precio de venta no puede ser negativo");
        }
        stockMin = stockMin == null ? BigDecimal.ZERO : stockMin;
        if (stockMin.signum() < 0) {
            throw new ValidationException("El stock mínimo no puede ser negativo");
        }
        if (stockMax != null && stockMax.compareTo(stockMin) < 0) {
            throw new ValidationException("El stock máximo no puede ser menor que el mínimo");
        }
    }
}

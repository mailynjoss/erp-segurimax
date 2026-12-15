package com.serlogin.api.inventario.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.flota.shared.domain.validation.Textos;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

/**
 * Factura de proveedor registrada a mano (sin XML del SRI). Las líneas se calculan aquí con las mismas reglas que la
 * base comprueba (ck_compra_detalle_cuadre): total = cantidad × precio − descuento, redondeado a 2 decimales; IVA de la
 * línea = total × tarifa / 100. La cabecera suma sus líneas: así el ingreso a bodega cuadra con la factura.
 */
public record CompraManual(long proveedorId, String numeroFactura, LocalDate fecha, List<Linea> lineas) {

    public record Linea(Long productoId, String codigoProveedor, String descripcion, BigDecimal cantidad,
                        BigDecimal precioUnitario, BigDecimal descuento, BigDecimal tarifaIva, BigDecimal factorConversion) {

        public Linea {
            descripcion = Textos.opcional(descripcion);
            codigoProveedor = Textos.opcional(codigoProveedor);
            if (descripcion == null) {
                throw ValidationException.required("descripción de la línea");
            }
            if (cantidad == null || cantidad.signum() <= 0) {
                throw new ValidationException("La cantidad de cada línea debe ser mayor que cero");
            }
            if (precioUnitario == null || precioUnitario.signum() < 0) {
                throw new ValidationException("El precio unitario no puede faltar ni ser negativo");
            }
            descuento = Dinero.ceroSiNulo(descuento);
            if (descuento.signum() < 0) {
                throw new ValidationException("El descuento no puede ser negativo");
            }
            tarifaIva = tarifaIva == null ? new BigDecimal("15.00") : tarifaIva;
            if (tarifaIva.signum() < 0 || tarifaIva.compareTo(new BigDecimal("100")) > 0) {
                throw new ValidationException("La tarifa de IVA debe estar entre 0 y 100");
            }
            factorConversion = factorConversion == null ? BigDecimal.ONE : factorConversion;
            if (factorConversion.signum() <= 0) {
                throw new ValidationException("El factor de conversión debe ser mayor que cero");
            }
            if (Dinero.redondear(cantidad.multiply(precioUnitario)).compareTo(descuento) < 0) {
                throw new ValidationException("El descuento de " + descripcion + " es mayor que el valor de la línea");
            }
        }

        public BigDecimal totalSinImpuesto() {
            return Dinero.redondear(cantidad.multiply(precioUnitario).subtract(descuento));
        }

        public BigDecimal valorIva() {
            return Dinero.redondear(totalSinImpuesto().multiply(tarifaIva).movePointLeft(2));
        }
    }

    public CompraManual {
        numeroFactura = Textos.opcional(numeroFactura);
        if (proveedorId <= 0) {
            throw ValidationException.required("proveedor");
        }
        if (numeroFactura == null) {
            throw ValidationException.required("número de factura");
        }
        if (fecha == null) {
            throw ValidationException.required("fecha");
        }
        if (lineas == null || lineas.isEmpty()) {
            throw new ValidationException("La compra necesita al menos una línea");
        }
        lineas = List.copyOf(lineas);
    }

    public BigDecimal subtotal() {
        return lineas.stream().map(Linea::totalSinImpuesto).reduce(BigDecimal.ZERO, BigDecimal::add);
    }

    public BigDecimal descuento() {
        return Dinero.redondear(lineas.stream().map(Linea::descuento).reduce(BigDecimal.ZERO, BigDecimal::add));
    }

    public BigDecimal iva() {
        return lineas.stream().map(Linea::valorIva).reduce(BigDecimal.ZERO, BigDecimal::add);
    }

    public BigDecimal total() {
        return subtotal().add(iva());
    }
}

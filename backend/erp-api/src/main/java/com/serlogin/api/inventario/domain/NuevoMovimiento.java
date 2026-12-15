package com.serlogin.api.inventario.domain;

import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import com.serlogin.api.flota.shared.domain.validation.Textos;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/**
 * Un movimiento de stock que crea la persona: inventario inicial, ingreso suelto (sin factura), egreso, transferencia
 * o venta. Los de tipo orden_trabajo y ajuste los genera la base (al cerrar una orden o aprobar un conteo) y los
 * ingresos de una compra se crean desde la compra. Se valida lo mismo que ck_movimiento_bodegas antes de ir a la base.
 */
public record NuevoMovimiento(String tipo, LocalDate fecha, Long bodegaOrigenId, Long bodegaDestinoId, String observacion,
                              String concepto, List<Linea> lineas) {

    public static final Set<String> TIPOS = Set.of("inventario_inicial", "ingreso", "egreso", "transferencia", "venta");

    public record Linea(long productoId, BigDecimal cantidad, BigDecimal costoUnitario, BigDecimal precioVenta,
                        String observacion) {
        public Linea {
            if (productoId <= 0) {
                throw ValidationException.required("producto de la línea");
            }
            if (cantidad == null || cantidad.signum() <= 0) {
                throw new ValidationException("La cantidad de cada línea debe ser mayor que cero");
            }
            if (costoUnitario != null && costoUnitario.signum() < 0) {
                throw new ValidationException("El costo unitario no puede ser negativo");
            }
            if (precioVenta != null && precioVenta.signum() < 0) {
                throw new ValidationException("El precio de venta no puede ser negativo");
            }
            observacion = Textos.opcional(observacion);
        }
    }

    public NuevoMovimiento {
        if (tipo == null || !TIPOS.contains(tipo)) {
            throw new ValidationException("Tipo de movimiento no válido. Use uno de " + TIPOS
                    + " (los consumos de órdenes y los ajustes los genera el sistema)");
        }
        fecha = fecha == null ? LocalDate.now() : fecha;
        observacion = Textos.opcional(observacion);
        concepto = Textos.opcional(concepto);
        boolean entra = tipo.equals("inventario_inicial") || tipo.equals("ingreso");
        boolean sale = tipo.equals("egreso") || tipo.equals("venta");
        if (entra && (bodegaDestinoId == null || bodegaOrigenId != null)) {
            throw new ValidationException("Un " + tipo + " lleva solo bodega de destino");
        }
        if (sale && (bodegaOrigenId == null || bodegaDestinoId != null)) {
            throw new ValidationException("Un " + tipo + " lleva solo bodega de origen");
        }
        if (tipo.equals("transferencia")) {
            if (bodegaOrigenId == null || bodegaDestinoId == null) {
                throw new ValidationException("Una transferencia lleva bodega de origen y de destino");
            }
            if (bodegaOrigenId.equals(bodegaDestinoId)) {
                throw new ValidationException("La bodega de origen y la de destino deben ser distintas");
            }
        }
        if (lineas == null || lineas.isEmpty()) {
            throw new ValidationException("El movimiento necesita al menos una línea");
        }
        Set<Long> vistos = new HashSet<>();
        for (Linea l : lineas) {
            if (!vistos.add(l.productoId())) {
                throw new ValidationException("Un producto va una sola vez por movimiento (producto " + l.productoId() + ")");
            }
            if (entra && l.costoUnitario() == null) {
                throw new ValidationException("En un " + tipo + " cada línea necesita su costo unitario");
            }
        }
        lineas = List.copyOf(lineas);
    }
}

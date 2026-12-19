package com.serlogin.api.shared.jdbc;

import com.serlogin.api.flota.shared.domain.exceptions.ConflictException;
import com.serlogin.api.flota.shared.domain.exceptions.ForbiddenException;
import com.serlogin.api.flota.shared.domain.exceptions.ValidationException;
import org.springframework.dao.DataAccessException;

import java.sql.SQLException;
import java.util.Map;

/**
 * Traduce lo que rechaza la base a errores con su código HTTP. Las reglas del negocio viven en triggers y
 * restricciones: el mensaje de un RAISE EXCEPTION ya está escrito para el usuario y se devuelve tal cual.
 * <ul>
 *   <li>P0001 (RAISE EXCEPTION de un trigger): 409, el estado no permite la operación.</li>
 *   <li>23505 unicidad, 23P01 exclusión (solapes): 409.</li>
 *   <li>23514 CHECK, 23502 NOT NULL, 23503 referencia inexistente, 22P02 / 22003 dato mal formado: 400.</li>
 *   <li>42501 sin privilegio o la seguridad por fila rechazó la fila: 403.</li>
 * </ul>
 * Cada módulo puede pasar mensajes propios por nombre de restricción (p. ej. "uq_producto_codigo").
 */
public final class ErroresBase {

    private ErroresBase() {
    }

    public static RuntimeException traducir(DataAccessException e) {
        return traducir(e, Map.of());
    }

    public static RuntimeException traducir(DataAccessException e, Map<String, String> mensajesPorRestriccion) {
        if (!(e.getMostSpecificCause() instanceof SQLException sql) || sql.getSQLState() == null) {
            return e;
        }
        String texto = limpiar(sql.getMessage());
        for (Map.Entry<String, String> m : mensajesPorRestriccion.entrySet()) {
            if (sql.getMessage() != null && sql.getMessage().contains(m.getKey())) {
                texto = m.getValue();
                break;
            }
        }
        // Stock insuficiente: la base lo marca como violación de ck_stock_no_negativo, pero es un conflicto de estado.
        if (sql.getMessage() != null && sql.getMessage().contains("ck_stock_no_negativo")
                || texto.startsWith("Stock insuficiente")) {
            return new ConflictException(texto);
        }
        return switch (sql.getSQLState()) {
            case "P0001", "23505", "23P01" -> new ConflictException(texto);
            case "23514", "23502", "23503", "22P02", "22003", "22001", "22007", "22008" -> new ValidationException(texto);
            case "42501" -> new ForbiddenException("No tiene permiso para esta operación sobre estos datos");
            default -> e;
        };
    }

    /** "ERROR: mensaje\n  Detail: ..." → "mensaje". */
    static String limpiar(String mensaje) {
        if (mensaje == null) {
            return "La base rechazó la operación";
        }
        String m = mensaje.startsWith("ERROR: ") ? mensaje.substring(7) : mensaje;
        int salto = m.indexOf('\n');
        return salto < 0 ? m.strip() : m.substring(0, salto).strip();
    }
}

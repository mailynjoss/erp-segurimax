package com.serlogin.api.ordenes.application;

import java.math.BigDecimal;
import java.time.Instant;
import java.time.LocalDate;
import java.util.List;

public final class VistasOrdenes {

    private VistasOrdenes() {
    }

    public record Orden(long id, String numero, String estado, long vehiculoId, String placa, Long cooperativaId,
                        String cooperativa, long tipoServicioId, String servicio, long tecnicoId, String tecnico,
                        long maletaId, String maleta, Long conductorId, String conductor, int kmApertura, Integer kmCierre,
                        Instant fechaApertura, Instant fechaCierre, BigDecimal mmLlantaDelantera,
                        BigDecimal mmLlantaTrasera, BigDecimal bateriaV, BigDecimal compresionPsi, BigDecimal bujiaKohm,
                        String tecnicoExterno, boolean incompleta, String observacion, BigDecimal costoTotal,
                        List<Linea> lineas, List<Archivo> archivos) {
    }

    public record Linea(long id, String tipo, Long productoId, String producto, String descripcion, BigDecimal cantidad,
                        BigDecimal costo) {
    }

    public record Archivo(long id, String nombre, String mime, Long bytes, Instant subidoEn) {
    }

    public record TipoServicio(long id, String codigo, String nombre, String categoriaVehiculo) {
    }

    public record EstadoAceite(long vehiculoId, String placa, String modelo, long cooperativaId, int kmActuales,
                               Integer kmUltimoCambio, LocalDate fechaUltimoCambio, Integer kmRecorridos,
                               Integer diasTranscurridos, Integer kmRestantes, Integer diasRestantes, String estado,
                               String texto) {
    }

    public record MedicionLlanta(LocalDate fecha, int km, BigDecimal mmDelantera, BigDecimal mmTrasera,
                                 BigDecimal desgasteDelanteraMmKm, BigDecimal desgasteTraseraMmKm) {
    }

    /** Historial de una moto: sus órdenes (más recientes primero), su aceite y la tendencia de sus llantas. */
    public record Historial(long vehiculoId, String placa, int kmActuales, String estadoVehiculo, EstadoAceite aceite,
                            List<Orden> ordenes, List<MedicionLlanta> llantas) {
    }

    public record Pagina<T>(List<T> elementos, int pagina, int tamano, long total) {
    }
}

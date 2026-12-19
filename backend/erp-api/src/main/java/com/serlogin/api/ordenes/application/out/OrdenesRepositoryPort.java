package com.serlogin.api.ordenes.application.out;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.ordenes.application.VistasOrdenes;
import com.serlogin.api.ordenes.domain.LineaOrden;
import com.serlogin.api.ordenes.domain.Mediciones;
import com.serlogin.api.ordenes.domain.NuevaOrden;
import com.serlogin.api.ordenes.domain.ParametrosAceite;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

/**
 * Órdenes de trabajo en serlogin_erp. Cada cooperativa tiene su taller: la orden, su técnico y su maleta son de la
 * cooperativa dueña de la moto (llaves compuestas de la base). Quién ve qué lo decide la seguridad por fila. Abrir, cerrar y anular disparan triggers de la base: la moto pasa a taller y
 * vuelve a operativa, al cerrar se descuentan los repuestos de la maleta (con su costo real) y queda registrado el
 * mantenimiento; al anular una orden cerrada los repuestos vuelven a la maleta.
 */
public interface OrdenesRepositoryPort {

    record Filtro(Long cooperativaId, String estado, Long vehiculoId, Long tecnicoId, LocalDate desde, LocalDate hasta, String texto,
                  int pagina, int tamano) {
    }

    VistasOrdenes.Pagina<VistasOrdenes.Orden> ordenes(Contexto c, Filtro f);

    Optional<VistasOrdenes.Orden> orden(Contexto c, long id);

    /** La maleta activa del técnico en la cooperativa dueña de la moto, si tiene. */
    Optional<Long> maletaDe(Contexto c, long tecnicoId, long vehiculoId);

    long abrir(Contexto c, NuevaOrden orden);

    void actualizar(Contexto c, long id, Mediciones mediciones, String observacion, String tecnicoExterno,
                    Boolean incompleta);

    void iniciar(Contexto c, long id);

    void cerrar(Contexto c, long id, int kmCierre, Mediciones mediciones);

    void anular(Contexto c, long id, String motivo);

    long agregarLinea(Contexto c, long ordenId, LineaOrden linea);

    void quitarLinea(Contexto c, long ordenId, long lineaId);

    List<VistasOrdenes.TipoServicio> tiposServicio(Contexto c);

    List<VistasOrdenes.EstadoAceite> aceite(Contexto c, String estado, Long cooperativaId);

    ParametrosAceite parametrosAceite(Contexto c);

    void guardarParametrosAceite(Contexto c, ParametrosAceite p);

    Optional<VistasOrdenes.Historial> historial(Contexto c, long vehiculoId);
}

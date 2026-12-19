package com.serlogin.api.ordenes.infrastructure.jdbc;

import com.serlogin.api.flota.shared.application.Contexto;
import com.serlogin.api.flota.shared.domain.exceptions.ConflictException;
import com.serlogin.api.flota.shared.domain.exceptions.NotFoundException;
import com.serlogin.api.ordenes.application.VistasOrdenes;
import com.serlogin.api.ordenes.application.out.OrdenesRepositoryPort;
import com.serlogin.api.ordenes.domain.LineaOrden;
import com.serlogin.api.ordenes.domain.Mediciones;
import com.serlogin.api.ordenes.domain.NuevaOrden;
import com.serlogin.api.ordenes.domain.ParametrosAceite;
import com.serlogin.api.shared.jdbc.ContextoJdbc;
import com.serlogin.api.shared.jdbc.ErroresBase;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.sql.Date;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.function.Supplier;

@Component
public class OrdenesJdbcAdapter implements OrdenesRepositoryPort {

    private static final Map<String, String> MENSAJES = Map.of(
            "uq_ot_vehiculo_abierta", "La moto ya tiene una orden abierta o en proceso",
            "uq_ot_detalle_producto", "Ese repuesto ya está en la orden: cambie la cantidad en su línea",
            "ck_ot_km_cierre", "El kilometraje de cierre no puede ser menor que el de apertura",
            "tipo_servicio_id_fkey", "El tipo de servicio no existe",
            "vehiculo_id_fkey", "El vehículo no existe",
            "producto_id_fkey", "El producto no existe",
            "fk_orden_trabajo_tecnico_id_org", "El técnico no tiene cuenta en la cooperativa dueña de la moto",
            "fk_orden_trabajo_maleta_id_org", "La maleta no es de la cooperativa dueña de la moto",
            "fk_orden_trabajo_vehiculo_id_org", "La moto no es de esa cooperativa");

    private final JdbcClient jdbc;

    public OrdenesJdbcAdapter(JdbcClient jdbc) {
        this.jdbc = jdbc;
    }

    private <T> T con(Contexto c, Supplier<T> trabajo) {
        ContextoJdbc.declarar(jdbc, c);
        try {
            return trabajo.get();
        } catch (DataAccessException e) {
            throw ErroresBase.traducir(e, MENSAJES);
        }
    }

    private static final String ORDEN_SELECT = """
            SELECT ot.orden_id, ot.numero, ot.estado, ot.vehiculo_id, v.placa, v.org_id AS cooperativa_id,
                   o.nombre AS cooperativa, ot.tipo_servicio_id, ts.nombre AS servicio, ot.tecnico_id,
                   u.nombres AS tecnico, ot.maleta_id, b.nombre AS maleta, ot.conductor_id, ot.km_apertura, ot.km_cierre,
                   ot.fecha_apertura, ot.fecha_cierre, ot.mm_llanta_del, ot.mm_llanta_tra, ot.bateria_v,
                   ot.compresion_psi, ot.bujia_kohm, ot.tecnico_externo, ot.incompleta, ot.observacion,
                   coalesce((SELECT sum(d.cantidad * d.costo) FROM ordenes.ot_detalle d WHERE d.orden_id = ot.orden_id), 0) AS costo_total,
                   count(*) OVER () AS total_filas
            FROM ordenes.orden_trabajo ot
            JOIN flota.vehiculo v ON v.vehiculo_id = ot.vehiculo_id
            LEFT JOIN registry.organizacion o ON o.org_id = v.org_id
            LEFT JOIN flota.tipo_servicio ts ON ts.tipo_servicio_id = ot.tipo_servicio_id
            LEFT JOIN registry.usuario u ON u.usuario_id = ot.tecnico_id
            LEFT JOIN inventario.bodega b ON b.bodega_id = ot.maleta_id
            """;

    private static VistasOrdenes.Orden orden(ResultSet rs, List<VistasOrdenes.Linea> lineas,
                                             List<VistasOrdenes.Archivo> archivos) throws SQLException {
        return new VistasOrdenes.Orden(rs.getLong("orden_id"), rs.getString("numero"), rs.getString("estado"),
                rs.getLong("vehiculo_id"), rs.getString("placa"), largo(rs, "cooperativa_id"), rs.getString("cooperativa"),
                rs.getLong("tipo_servicio_id"), rs.getString("servicio"), rs.getLong("tecnico_id"), rs.getString("tecnico"),
                rs.getLong("maleta_id"), rs.getString("maleta"), largo(rs, "conductor_id"), null,
                rs.getInt("km_apertura"), entero(rs, "km_cierre"), instante(rs, "fecha_apertura"),
                instante(rs, "fecha_cierre"), rs.getBigDecimal("mm_llanta_del"), rs.getBigDecimal("mm_llanta_tra"),
                rs.getBigDecimal("bateria_v"), rs.getBigDecimal("compresion_psi"), rs.getBigDecimal("bujia_kohm"),
                rs.getString("tecnico_externo"), rs.getBoolean("incompleta"), rs.getString("observacion"),
                rs.getBigDecimal("costo_total"), lineas, archivos);
    }

    @Override
    @Transactional(readOnly = true)
    public VistasOrdenes.Pagina<VistasOrdenes.Orden> ordenes(Contexto c, Filtro f) {
        return con(c, () -> {
            List<Long> total = new ArrayList<>();
            List<VistasOrdenes.Orden> filas = jdbc.sql(ORDEN_SELECT + """
                             WHERE (CAST(:coop AS bigint) IS NULL OR ot.org_id = :coop)
                               AND (CAST(:estado AS text) IS NULL OR ot.estado = :estado)
                               AND (CAST(:veh AS bigint) IS NULL OR ot.vehiculo_id = :veh)
                               AND (CAST(:tec AS bigint) IS NULL OR ot.tecnico_id = :tec)
                               AND (CAST(:desde AS date) IS NULL OR ot.fecha_apertura >= CAST(:desde AS date))
                               AND (CAST(:hasta AS date) IS NULL OR ot.fecha_apertura < CAST(:hasta AS date) + 1)
                               AND (CAST(:t AS text) IS NULL OR ot.numero ILIKE :t OR v.placa ILIKE :t)
                             ORDER BY ot.fecha_apertura DESC, ot.orden_id DESC LIMIT :lim OFFSET :off""")
                    .param("coop", f.cooperativaId()).param("estado", f.estado()).param("veh", f.vehiculoId())
                    .param("tec", f.tecnicoId()).param("desde", fecha(f.desde())).param("hasta", fecha(f.hasta()))
                    .param("t", f.texto() == null ? null : "%" + f.texto().strip() + "%")
                    .param("lim", f.tamano()).param("off", (long) f.pagina() * f.tamano())
                    .query((rs, n) -> {
                        if (n == 0) {
                            total.add(rs.getLong("total_filas"));
                        }
                        return orden(rs, List.of(), List.of());
                    }).list();
            return new VistasOrdenes.Pagina<>(filas, f.pagina(), f.tamano(), total.isEmpty() ? 0 : total.get(0));
        });
    }

    @Override
    @Transactional(readOnly = true)
    public Optional<VistasOrdenes.Orden> orden(Contexto c, long id) {
        return con(c, () -> leerOrden(c, id));
    }

    private Optional<VistasOrdenes.Orden> leerOrden(Contexto c, long id) {
        List<VistasOrdenes.Linea> lineas = jdbc.sql("""
                        SELECT d.detalle_id, d.tipo, d.producto_id, p.codigo || ' ' || p.nombre AS producto, d.descripcion,
                               d.cantidad, d.costo
                        FROM ordenes.ot_detalle d LEFT JOIN inventario.producto p ON p.producto_id = d.producto_id
                        WHERE d.orden_id = ? ORDER BY d.detalle_id""")
                .param(id)
                .query((rs, n) -> new VistasOrdenes.Linea(rs.getLong("detalle_id"), rs.getString("tipo"),
                        largo(rs, "producto_id"), rs.getString("producto"), rs.getString("descripcion"),
                        rs.getBigDecimal("cantidad"), rs.getBigDecimal("costo")))
                .list();
        List<VistasOrdenes.Archivo> archivos = jdbc.sql("""
                        SELECT archivo_id, nombre, mime, bytes, created_at FROM comun.archivo
                        WHERE entidad = 'orden_trabajo' AND entidad_id = ? ORDER BY archivo_id""")
                .param(id)
                .query((rs, n) -> new VistasOrdenes.Archivo(rs.getLong("archivo_id"), rs.getString("nombre"),
                        rs.getString("mime"), largo(rs, "bytes"), instante(rs, "created_at")))
                .list();
        return jdbc.sql(ORDEN_SELECT + " WHERE ot.orden_id = ?").param(id)
                .query((rs, n) -> orden(rs, lineas, archivos)).optional();
    }

    @Override
    @Transactional(readOnly = true)
    public Optional<Long> maletaDe(Contexto c, long tecnicoId, long vehiculoId) {
        return con(c, () -> jdbc.sql("""
                        SELECT b.bodega_id FROM inventario.bodega b JOIN flota.vehiculo v ON v.org_id = b.org_id
                        WHERE v.vehiculo_id = ? AND b.tipo = 'maleta' AND b.responsable_id = ? AND b.activo""")
                .param(vehiculoId).param(tecnicoId).query(Long.class).optional());
    }

    @Override
    @Transactional
    public long abrir(Contexto c, NuevaOrden o) {
        return con(c, () -> jdbc.sql("""
                        INSERT INTO ordenes.orden_trabajo (org_id, numero, vehiculo_id, tipo_servicio_id, tecnico_id,
                            maleta_id, conductor_id, km_apertura, tecnico_externo, observacion)
                        SELECT v.org_id, '', v.vehiculo_id, ?, ?, ?, ?, ?, ?, ?
                        FROM flota.vehiculo v WHERE v.vehiculo_id = ?
                        RETURNING orden_id""")
                .param(o.tipoServicioId()).param(o.tecnicoId())
                .param(o.maletaId()).param(o.conductorId()).param(o.kmApertura()).param(o.tecnicoExterno())
                .param(o.observacion()).param(o.vehiculoId())
                .query(Long.class).optional()
                .orElseThrow(() -> new NotFoundException("No existe el vehículo " + o.vehiculoId())));
    }

    @Override
    @Transactional
    public void actualizar(Contexto c, long id, Mediciones m, String observacion, String tecnicoExterno,
                           Boolean incompleta) {
        con(c, () -> {
            int n = jdbc.sql("""
                            UPDATE ordenes.orden_trabajo SET
                                mm_llanta_del = coalesce(?, mm_llanta_del), mm_llanta_tra = coalesce(?, mm_llanta_tra),
                                bateria_v = coalesce(?, bateria_v), compresion_psi = coalesce(?, compresion_psi),
                                bujia_kohm = coalesce(?, bujia_kohm), observacion = coalesce(?, observacion),
                                tecnico_externo = coalesce(?, tecnico_externo), incompleta = coalesce(?, incompleta)
                            WHERE orden_id = ? AND estado IN ('abierta', 'en_proceso')""")
                    .param(m.mmLlantaDelantera()).param(m.mmLlantaTrasera()).param(m.bateriaV()).param(m.compresionPsi())
                    .param(m.bujiaKohm()).param(observacion).param(tecnicoExterno).param(incompleta)
                    .param(id).update();
            if (n == 0) {
                throw new ConflictException("Solo una orden abierta o en proceso se modifica");
            }
            return n;
        });
    }

    @Override
    @Transactional
    public void iniciar(Contexto c, long id) {
        con(c, () -> {
            int n = jdbc.sql("UPDATE ordenes.orden_trabajo SET estado = 'en_proceso' WHERE orden_id = ? AND estado = 'abierta'")
                    .param(id).update();
            if (n == 0) {
                throw new ConflictException("Solo una orden abierta pasa a en proceso");
            }
            return n;
        });
    }

    @Override
    @Transactional
    public void cerrar(Contexto c, long id, int kmCierre, Mediciones m) {
        con(c, () -> {
            int n = jdbc.sql("""
                            UPDATE ordenes.orden_trabajo SET estado = 'cerrada', km_cierre = ?, fecha_cierre = now(),
                                mm_llanta_del = coalesce(?, mm_llanta_del), mm_llanta_tra = coalesce(?, mm_llanta_tra),
                                bateria_v = coalesce(?, bateria_v), compresion_psi = coalesce(?, compresion_psi),
                                bujia_kohm = coalesce(?, bujia_kohm)
                            WHERE orden_id = ? AND estado IN ('abierta', 'en_proceso')""")
                    .param(kmCierre).param(m.mmLlantaDelantera()).param(m.mmLlantaTrasera()).param(m.bateriaV())
                    .param(m.compresionPsi()).param(m.bujiaKohm()).param(id).update();
            if (n == 0) {
                throw new ConflictException("Solo una orden abierta o en proceso se cierra");
            }
            return n;
        });
    }

    @Override
    @Transactional
    public void anular(Contexto c, long id, String motivo) {
        con(c, () -> {
            // La tabla no tiene columna de motivo: queda al final de la observación.
            int n = jdbc.sql("""
                            UPDATE ordenes.orden_trabajo SET estado = 'anulada',
                                observacion = CASE WHEN CAST(? AS text) IS NULL THEN observacion
                                                   ELSE concat_ws(E'\\n', observacion, 'Anulada: ' || ?) END
                            WHERE orden_id = ? AND estado <> 'anulada'""")
                    .param(motivo).param(motivo).param(id).update();
            if (n == 0) {
                throw new ConflictException("La orden ya está anulada");
            }
            return n;
        });
    }

    @Override
    @Transactional
    public long agregarLinea(Contexto c, long ordenId, LineaOrden l) {
        return con(c, () -> {
            existe(c, ordenId);
            return jdbc.sql("""
                            INSERT INTO ordenes.ot_detalle (orden_id, tipo, producto_id, descripcion, cantidad, costo)
                            VALUES (?, ?, ?, ?, ?, ?) RETURNING detalle_id""")
                    .param(ordenId).param(l.tipo()).param(l.productoId()).param(l.descripcion()).param(l.cantidad())
                    .param(l.costo()).query(Long.class).single();
        });
    }

    @Override
    @Transactional
    public void quitarLinea(Contexto c, long ordenId, long lineaId) {
        con(c, () -> {
            existe(c, ordenId);
            int n = jdbc.sql("DELETE FROM ordenes.ot_detalle WHERE detalle_id = ? AND orden_id = ?")
                    .param(lineaId).param(ordenId).update();
            if (n == 0) {
                throw new NotFoundException("La orden no tiene la línea " + lineaId);
            }
            return n;
        });
    }

    private void existe(Contexto c, long ordenId) {
        if (jdbc.sql("SELECT 1 FROM ordenes.orden_trabajo WHERE orden_id = ?")
                .param(ordenId).query(Integer.class).optional().isEmpty()) {
            throw new NotFoundException("No existe la orden " + ordenId);
        }
    }

    // ── Catálogos, aceite e historial ──

    @Override
    @Transactional(readOnly = true)
    public List<VistasOrdenes.TipoServicio> tiposServicio(Contexto c) {
        return con(c, () -> jdbc.sql("""
                        SELECT tipo_servicio_id, codigo, nombre, categoria_vehiculo FROM flota.tipo_servicio
                        WHERE activo ORDER BY nombre""")
                .query((rs, n) -> new VistasOrdenes.TipoServicio(rs.getLong(1), rs.getString(2), rs.getString(3),
                        rs.getString(4)))
                .list());
    }

    private static final String ACEITE_SELECT = """
            SELECT vehiculo_id, placa, modelo, org_id, km_actuales, km_ultimo_cambio, fecha_ultimo_cambio, km_recorridos,
                   dias_transcurridos, km_restantes, dias_restantes, estado, texto_corto
            FROM flota.v_estado_aceite
            """;

    private static VistasOrdenes.EstadoAceite aceite(ResultSet rs, int n) throws SQLException {
        return new VistasOrdenes.EstadoAceite(rs.getLong("vehiculo_id"), rs.getString("placa"), rs.getString("modelo"),
                rs.getLong("org_id"), rs.getInt("km_actuales"), entero(rs, "km_ultimo_cambio"),
                rs.getObject("fecha_ultimo_cambio", LocalDate.class), entero(rs, "km_recorridos"),
                entero(rs, "dias_transcurridos"), entero(rs, "km_restantes"), entero(rs, "dias_restantes"),
                rs.getString("estado"), rs.getString("texto_corto"));
    }

    @Override
    @Transactional(readOnly = true)
    public List<VistasOrdenes.EstadoAceite> aceite(Contexto c, String estado, Long cooperativaId) {
        return con(c, () -> jdbc.sql(ACEITE_SELECT + """
                         WHERE (CAST(:estado AS text) IS NULL OR estado = :estado)
                           AND (CAST(:coop AS bigint) IS NULL OR org_id = :coop)
                         ORDER BY CASE estado WHEN 'vencido' THEN 0 WHEN 'preventivo' THEN 1 WHEN 'sin_registro' THEN 2 ELSE 3 END,
                                  km_restantes NULLS LAST, placa""")
                .param("estado", estado).param("coop", cooperativaId)
                .query(OrdenesJdbcAdapter::aceite).list());
    }

    @Override
    @Transactional(readOnly = true)
    public ParametrosAceite parametrosAceite(Contexto c) {
        return con(c, () -> {
            Map<String, String> v = new HashMap<>();
            jdbc.sql("SELECT clave, valor FROM comun.parametro WHERE clave IN ('ciclo_km', 'ciclo_dias', 'aviso_pct')")
                    .query((ResultSet rs) -> {
                        v.put(rs.getString(1), rs.getString(2));
                    });
            return new ParametrosAceite(Integer.parseInt(v.getOrDefault("ciclo_km", "3000")),
                    Integer.parseInt(v.getOrDefault("ciclo_dias", "90")), new BigDecimal(v.getOrDefault("aviso_pct", "0.80")));
        });
    }

    @Override
    @Transactional
    public void guardarParametrosAceite(Contexto c, ParametrosAceite p) {
        con(c, () -> {
            guardar("ciclo_km", Integer.toString(p.cicloKm()), "int", "Kilómetros para el cambio de aceite");
            guardar("ciclo_dias", Integer.toString(p.cicloDias()), "int", "Días máximos entre cambios de aceite");
            guardar("aviso_pct", p.avisoPct().toPlainString(), "numeric",
                    "Porcentaje del ciclo al que se emite aviso preventivo (0.80 = 80%)");
            return null;
        });
    }

    private void guardar(String clave, String valor, String tipo, String descripcion) {
        jdbc.sql("""
                        INSERT INTO comun.parametro (clave, valor, tipo_dato, descripcion) VALUES (?, ?, ?, ?)
                        ON CONFLICT (clave) DO UPDATE SET valor = EXCLUDED.valor, updated_at = now()""")
                .param(clave).param(valor).param(tipo).param(descripcion).update();
    }

    @Override
    @Transactional(readOnly = true)
    public Optional<VistasOrdenes.Historial> historial(Contexto c, long vehiculoId) {
        return con(c, () -> {
            Optional<Object[]> v = jdbc.sql("SELECT placa, km_actuales, estado FROM flota.vehiculo WHERE vehiculo_id = ?")
                    .param(vehiculoId)
                    .query((rs, n) -> new Object[]{rs.getString(1), rs.getInt(2), rs.getString(3)}).optional();
            if (v.isEmpty()) {
                return Optional.<VistasOrdenes.Historial>empty();
            }
            VistasOrdenes.EstadoAceite aceite = jdbc.sql(ACEITE_SELECT + " WHERE vehiculo_id = ?").param(vehiculoId)
                    .query(OrdenesJdbcAdapter::aceite).optional().orElse(null);
            List<Long> ids = jdbc.sql("""
                            SELECT orden_id FROM ordenes.orden_trabajo WHERE vehiculo_id = ?
                            ORDER BY fecha_apertura DESC, orden_id DESC""")
                    .param(vehiculoId).query(Long.class).list();
            List<VistasOrdenes.Orden> ordenes = new ArrayList<>();
            for (Long id : ids) {
                leerOrden(c, id).ifPresent(ordenes::add);
            }
            List<VistasOrdenes.MedicionLlanta> llantas = jdbc.sql("""
                            SELECT m.fecha, m.km, m.mm_llanta_del, m.mm_llanta_tra, t.desgaste_del_mm_km, t.desgaste_tra_mm_km
                            FROM flota.v_medicion_llanta_moto m
                            LEFT JOIN flota.v_tendencia_llantas t ON t.vehiculo_id = m.vehiculo_id AND t.fecha = m.fecha AND t.km = m.km
                            WHERE m.vehiculo_id = ? ORDER BY m.fecha, m.km""")
                    .param(vehiculoId)
                    .query((rs, n) -> new VistasOrdenes.MedicionLlanta(rs.getObject("fecha", LocalDate.class),
                            rs.getInt("km"), rs.getBigDecimal("mm_llanta_del"), rs.getBigDecimal("mm_llanta_tra"),
                            rs.getBigDecimal("desgaste_del_mm_km"), rs.getBigDecimal("desgaste_tra_mm_km")))
                    .list();
            return Optional.of(new VistasOrdenes.Historial(vehiculoId, (String) v.get()[0], (Integer) v.get()[1],
                    (String) v.get()[2], aceite, ordenes, llantas));
        });
    }

    // ── Conversión ──

    private static Long largo(ResultSet rs, String columna) throws SQLException {
        long v = rs.getLong(columna);
        return rs.wasNull() ? null : v;
    }

    private static Integer entero(ResultSet rs, String columna) throws SQLException {
        int v = rs.getInt(columna);
        return rs.wasNull() ? null : v;
    }

    private static Instant instante(ResultSet rs, String columna) throws SQLException {
        Timestamp t = rs.getTimestamp(columna);
        return t == null ? null : t.toInstant();
    }

    private static Date fecha(LocalDate f) {
        return f == null ? null : Date.valueOf(f);
    }
}

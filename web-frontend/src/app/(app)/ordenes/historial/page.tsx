'use client';

import { useEffect, useState, useCallback } from 'react';
import { api, getToken } from '@/lib/api';
import { OrdenListItem, OrdenListResponse } from '@/lib/types';
import { Button } from '@/components/ui/Button';
import { Skeleton } from '@/components/ui/Skeleton';
import { Modal } from '@/components/ui/Modal';

const API_URL = process.env.NEXT_PUBLIC_API_URL || 'http://localhost:4000/api';

function BadgeMm({ val }: { val: string | null }) {
  if (!val) return <span className="text-muted text-xs">—</span>;
  const n = parseFloat(val);
  const color =
    n <= 2 ? 'bg-red-100 text-red-700' : n <= 4 ? 'bg-amber-100 text-amber-700' : 'bg-green-100 text-green-700';
  return <span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${color}`}>{n} mm</span>;
}

function RolBadge({ ok }: { ok: boolean }) {
  return ok ? (
    <span className="inline-block h-3 w-3 rounded-full bg-green-500" title="Realizado" />
  ) : (
    <span className="inline-block h-3 w-3 rounded-full bg-[#D9DDD8]" title="No aplica" />
  );
}

function DetalleOrden({ orden, onClose }: { orden: OrdenListItem; onClose: () => void }) {
  const fecha = new Date(orden.fecha).toLocaleDateString('es-EC', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
  });
  const recorrido = orden.km && orden.kmAnterior ? orden.km - orden.kmAnterior : null;

  return (
    <Modal open onClose={onClose} wide>
      <div className="pr-6">
        <div className="mb-4 flex items-start gap-3">
          <div className="flex h-10 w-10 flex-shrink-0 items-center justify-center rounded-xl bg-navy text-white text-sm font-bold">
            OT
          </div>
          <div>
            <h2 className="text-lg font-bold text-navy">Orden #{orden.numero}</h2>
            <p className="text-sm text-muted">
              {orden.placa} · {fecha} · {orden.tecnico}
            </p>
          </div>
        </div>

        <div className="mb-4 grid grid-cols-2 gap-3 rounded-xl bg-bg p-4 text-[13px]">
          <div>
            <span className="text-muted">KM actual</span>
            <p className="font-semibold">{orden.km?.toLocaleString('es-EC') ?? '—'}</p>
          </div>
          <div>
            <span className="text-muted">KM anterior</span>
            <p className="font-semibold">{orden.kmAnterior?.toLocaleString('es-EC') ?? '—'}</p>
          </div>
          <div>
            <span className="text-muted">Recorrido</span>
            <p className="font-semibold">{recorrido != null ? `${recorrido.toLocaleString('es-EC')} km` : '—'}</p>
          </div>
          <div>
            <span className="text-muted">Técnico registrador</span>
            <p className="font-semibold">{orden.usuario?.nombre ?? '—'}</p>
          </div>
        </div>

        <h3 className="mb-2 text-[11px] font-bold uppercase tracking-widest text-muted">Servicios fijos</h3>
        <div className="mb-4 grid grid-cols-2 gap-y-1.5 text-[13px]">
          {[
            [orden.svFiltroAire, 'Filtro de aire'],
            [orden.svLubricCadena, 'Lubricación cadena'],
            [orden.svFrenoDelantero, 'Freno delantero'],
            [orden.svFrenoTrasero, 'Freno trasero'],
            [orden.svEngraseGeneral, 'Engrase general'],
          ].map(([ok, label]) => (
            <div key={label as string} className="flex items-center gap-2">
              <RolBadge ok={ok as boolean} />
              <span>{label as string}</span>
            </div>
          ))}
        </div>

        <h3 className="mb-2 text-[11px] font-bold uppercase tracking-widest text-muted">Mediciones</h3>
        <div className="mb-4 grid grid-cols-2 gap-y-1.5 text-[13px]">
          <div className="flex items-center gap-2">
            <span className="text-muted">Llanta delantera</span>
            <BadgeMm val={orden.medMmDelantera} />
          </div>
          <div className="flex items-center gap-2">
            <span className="text-muted">Llanta trasera</span>
            <BadgeMm val={orden.medMmTrasera} />
          </div>
          <div>
            <span className="text-muted">Batería</span>
            <span className="ml-2 font-semibold">{orden.medBateria ? `${orden.medBateria}V` : '—'}</span>
          </div>
          <div>
            <span className="text-muted">Compresión</span>
            <span className="ml-2 font-semibold">{orden.medCompresion ? `${orden.medCompresion} PSI` : '—'}</span>
          </div>
        </div>

        {(orden.svCambioAceite || orden.svCambioTubo || orden.svLlantaDelantera || orden.svLlantaTrasera || orden.svKitArrastre) && (
          <>
            <h3 className="mb-2 text-[11px] font-bold uppercase tracking-widest text-muted">Servicios variables</h3>
            <div className="mb-4 grid grid-cols-2 gap-y-1.5 text-[13px]">
              {orden.svCambioAceite && (
                <div className="flex items-center gap-2 col-span-2">
                  <RolBadge ok />
                  <span>Cambio de aceite — {orden.svTipoAceite ?? ''}</span>
                </div>
              )}
              {orden.svCambioTubo && <div className="flex items-center gap-2"><RolBadge ok /><span>Cambio tubo</span></div>}
              {orden.svLlantaDelantera && <div className="flex items-center gap-2"><RolBadge ok /><span>Llanta delantera</span></div>}
              {orden.svLlantaTrasera && <div className="flex items-center gap-2"><RolBadge ok /><span>Llanta trasera</span></div>}
              {orden.svKitArrastre && <div className="flex items-center gap-2"><RolBadge ok /><span>Kit arrastre</span></div>}
            </div>
          </>
        )}

        {orden.detalles.length > 0 && (
          <>
            <h3 className="mb-2 text-[11px] font-bold uppercase tracking-widest text-muted">Repuestos usados</h3>
            <div className="mb-4 overflow-hidden rounded-xl border border-line">
              <table className="w-full text-[13px]">
                <thead className="bg-navy text-white">
                  <tr>
                    <th className="px-3 py-2 text-left text-[11px] uppercase tracking-wide">Código</th>
                    <th className="px-3 py-2 text-left text-[11px] uppercase tracking-wide">Producto</th>
                    <th className="px-3 py-2 text-center text-[11px] uppercase tracking-wide">Cant.</th>
                  </tr>
                </thead>
                <tbody>
                  {orden.detalles.map((d) => (
                    <tr key={d.id} className="border-b border-line last:border-0">
                      <td className="px-3 py-2 font-mono text-[12px]">{d.producto.codigo}</td>
                      <td className="px-3 py-2">{d.producto.nombre}</td>
                      <td className="px-3 py-2 text-center font-semibold">{d.cantidad}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </>
        )}

        {orden.observacion && (
          <>
            <h3 className="mb-1 text-[11px] font-bold uppercase tracking-widest text-muted">Observaciones</h3>
            <p className="mb-4 rounded-xl bg-amber-50 p-3 text-[13px] text-amber-800 border border-amber-200">{orden.observacion}</p>
          </>
        )}

        {orden.llantaPendienteConductor && (
          <div className="mb-4 rounded-xl bg-red-50 border border-red-200 p-3 text-[13px] text-red-700 font-semibold">
            ⚠ Llanta pendiente — conductor informado
          </div>
        )}

        <div className="flex justify-end gap-2">
          <Button variant="ghost" small onClick={onClose}>Cerrar</Button>
          <Button
            variant="gold"
            small
            onClick={() => {
              const token = getToken();
              const url = `${API_URL}/ordenes/${orden.id}/pdf`;
              const a = document.createElement('a');
              a.href = url;
              a.setAttribute('download', `OT-${orden.numero}-${orden.placa}.pdf`);
              // Fetch with auth header for PDF
              fetch(url, { headers: token ? { Authorization: `Bearer ${token}` } : {} })
                .then((r) => r.blob())
                .then((blob) => {
                  a.href = URL.createObjectURL(blob);
                  document.body.appendChild(a);
                  a.click();
                  document.body.removeChild(a);
                });
            }}
          >
            Descargar PDF
          </Button>
        </div>
      </div>
    </Modal>
  );
}

export default function HistorialPage() {
  const [data, setData] = useState<OrdenListResponse | null>(null);
  const [loading, setLoading] = useState(false);
  const [detalle, setDetalle] = useState<OrdenListItem | null>(null);

  const [filtros, setFiltros] = useState({
    placa: '',
    tecnico: '',
    fechaDesde: '',
    fechaHasta: '',
  });
  const [pagina, setPagina] = useState(1);

  const cargar = useCallback(async () => {
    setLoading(true);
    try {
      const params = new URLSearchParams({ pagina: String(pagina), limite: '20' });
      if (filtros.placa) params.set('placa', filtros.placa);
      if (filtros.tecnico) params.set('tecnico', filtros.tecnico);
      if (filtros.fechaDesde) params.set('fechaDesde', filtros.fechaDesde);
      if (filtros.fechaHasta) params.set('fechaHasta', filtros.fechaHasta);
      const res = await api.get<OrdenListResponse>(`/ordenes?${params}`);
      setData(res);
    } finally {
      setLoading(false);
    }
  }, [filtros, pagina]);

  useEffect(() => { cargar(); }, [cargar]);

  const totalPag = data ? Math.ceil(data.total / data.limite) : 0;

  return (
    <section className="pt-6">
      <div className="mb-5 flex flex-wrap items-end gap-3">
        <div>
          <label className="mb-1 block text-[11px] font-semibold uppercase tracking-widest text-muted">Placa</label>
          <input
            className="input w-32 uppercase"
            placeholder="ABC-123"
            value={filtros.placa}
            onChange={(e) => { setFiltros((f) => ({ ...f, placa: e.target.value })); setPagina(1); }}
          />
        </div>
        <div>
          <label className="mb-1 block text-[11px] font-semibold uppercase tracking-widest text-muted">Técnico</label>
          <input
            className="input w-40"
            placeholder="Nombre"
            value={filtros.tecnico}
            onChange={(e) => { setFiltros((f) => ({ ...f, tecnico: e.target.value })); setPagina(1); }}
          />
        </div>
        <div>
          <label className="mb-1 block text-[11px] font-semibold uppercase tracking-widest text-muted">Desde</label>
          <input
            type="date"
            className="input"
            value={filtros.fechaDesde}
            onChange={(e) => { setFiltros((f) => ({ ...f, fechaDesde: e.target.value })); setPagina(1); }}
          />
        </div>
        <div>
          <label className="mb-1 block text-[11px] font-semibold uppercase tracking-widest text-muted">Hasta</label>
          <input
            type="date"
            className="input"
            value={filtros.fechaHasta}
            onChange={(e) => { setFiltros((f) => ({ ...f, fechaHasta: e.target.value })); setPagina(1); }}
          />
        </div>
        <Button
          variant="ghost"
          small
          onClick={() => { setFiltros({ placa: '', tecnico: '', fechaDesde: '', fechaHasta: '' }); setPagina(1); }}
        >
          Limpiar
        </Button>
      </div>

      {data && (
        <p className="mb-3 text-[13px] text-muted">
          {data.total} {data.total === 1 ? 'orden encontrada' : 'órdenes encontradas'}
        </p>
      )}

      <div className="overflow-hidden rounded-2xl border border-line bg-card">
        <div className="overflow-x-auto">
          <table className="w-full text-[13px]">
            <thead className="bg-navy text-white">
              <tr>
                {['#', 'Placa', 'Fecha', 'KM', 'Técnico', 'Servicios', 'Repuestos', 'PDF'].map((h) => (
                  <th key={h} className="px-3 py-3 text-left text-[11px] uppercase tracking-wide whitespace-nowrap">
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {loading ? (
                Array.from({ length: 8 }).map((_, i) => (
                  <tr key={i} className="border-b border-line">
                    {Array.from({ length: 8 }).map((__, j) => (
                      <td key={j} className="px-3 py-2.5">
                        <Skeleton className="h-4 w-full" />
                      </td>
                    ))}
                  </tr>
                ))
              ) : !data || data.items.length === 0 ? (
                <tr>
                  <td colSpan={8} className="p-12 text-center text-muted">
                    No hay órdenes registradas con esos filtros.
                  </td>
                </tr>
              ) : (
                data.items.map((o) => {
                  const serviciosCont = [o.svFiltroAire, o.svLubricCadena, o.svFrenoDelantero, o.svFrenoTrasero, o.svEngraseGeneral, o.svCambioAceite, o.svCambioTubo, o.svLlantaDelantera, o.svLlantaTrasera, o.svKitArrastre].filter(Boolean).length;
                  const fecha = new Date(o.fecha).toLocaleDateString('es-EC', { day: '2-digit', month: '2-digit', year: 'numeric' });
                  return (
                    <tr
                      key={o.id}
                      className="cursor-pointer border-b border-line transition-colors duration-100 hover:bg-bg"
                      onClick={() => setDetalle(o)}
                    >
                      <td className="px-3 py-2.5 font-mono font-semibold text-navy">{o.numero}</td>
                      <td className="px-3 py-2.5 font-bold tracking-wider">{o.placa}</td>
                      <td className="px-3 py-2.5 whitespace-nowrap">{fecha}</td>
                      <td className="px-3 py-2.5 text-right font-semibold">{o.km?.toLocaleString('es-EC') ?? '—'}</td>
                      <td className="px-3 py-2.5">{o.tecnico}</td>
                      <td className="px-3 py-2.5 text-center">
                        <span className="inline-flex items-center gap-1 rounded-full bg-green-100 px-2 py-0.5 text-[11px] font-semibold text-green-700">
                          {serviciosCont} svs.
                        </span>
                      </td>
                      <td className="px-3 py-2.5 text-center">
                        {o.detalles.length > 0 ? (
                          <span className="inline-flex items-center gap-1 rounded-full bg-blue-100 px-2 py-0.5 text-[11px] font-semibold text-blue-700">
                            {o.detalles.length} ítems
                          </span>
                        ) : (
                          <span className="text-muted">—</span>
                        )}
                      </td>
                      <td className="px-3 py-2.5" onClick={(e) => e.stopPropagation()}>
                        <button
                          className="cursor-pointer rounded-lg bg-gold px-3 py-1 text-[12px] font-bold text-navy-d transition-colors hover:bg-gold-d"
                          onClick={() => {
                            const token = getToken();
                            const url = `${API_URL}/ordenes/${o.id}/pdf`;
                            fetch(url, { headers: token ? { Authorization: `Bearer ${token}` } : {} })
                              .then((r) => r.blob())
                              .then((blob) => {
                                const a = document.createElement('a');
                                a.href = URL.createObjectURL(blob);
                                a.download = `OT-${o.numero}-${o.placa}.pdf`;
                                document.body.appendChild(a);
                                a.click();
                                document.body.removeChild(a);
                              });
                          }}
                        >
                          PDF
                        </button>
                      </td>
                    </tr>
                  );
                })
              )}
            </tbody>
          </table>
        </div>
      </div>

      {totalPag > 1 && (
        <div className="mt-4 flex items-center justify-center gap-2">
          <Button variant="ghost" small disabled={pagina <= 1} onClick={() => setPagina((p) => p - 1)}>
            ← Anterior
          </Button>
          <span className="text-sm text-muted">
            Página {pagina} de {totalPag}
          </span>
          <Button variant="ghost" small disabled={pagina >= totalPag} onClick={() => setPagina((p) => p + 1)}>
            Siguiente →
          </Button>
        </div>
      )}

      {detalle && <DetalleOrden orden={detalle} onClose={() => setDetalle(null)} />}
    </section>
  );
}

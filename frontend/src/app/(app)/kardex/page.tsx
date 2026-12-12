'use client';

import { useEffect, useState } from 'react';
import { api } from '@/lib/api';
import { KardexFila } from '@/lib/types';
import { Pill } from '@/components/ui/Pill';
import { Button } from '@/components/ui/Button';
import { ComprobanteModal } from '@/components/comprobante/ComprobanteModal';
import { Comprobante } from '@/components/comprobante/ComprobanteImprimible';

const FILTROS: { key: string; label: string }[] = [
  { key: 'all', label: 'Todos' },
  { key: 'FACTURA_COMPRA', label: 'Compras' },
  { key: 'EGRESO_BODEGA', label: 'Egresos' },
  { key: 'INGRESO_BODEGA', label: 'Ingresos' },
  { key: 'ORDEN_TRABAJO', label: 'Órdenes' },
  { key: 'AJUSTE', label: 'Ajustes' },
];

const PILL_TONE: Record<string, 'buy' | 'ok' | 'neg' | 'vac'> = {
  'Factura De Compra': 'buy',
  'Ingreso De Bodega': 'ok',
  'Egreso De Bodega': 'neg',
  'Orden de Trabajo': 'neg',
  Ajuste: 'vac',
};

export default function KardexPage() {
  const [filas, setFilas] = useState<KardexFila[]>([]);
  const [total, setTotal] = useState(0);
  const [tipo, setTipo] = useState('all');
  const [q, setQ] = useState('');
  const [doc, setDoc] = useState<Comprobante[] | null>(null);

  async function cargar() {
    const data = await api.get<{ items: KardexFila[]; total: number }>(
      `/kardex?tipo=${tipo}&q=${encodeURIComponent(q)}&pageSize=500`
    );
    setFilas(data.items);
    setTotal(data.total);
  }

  useEffect(() => {
    cargar();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tipo, q]);

  async function verComprobante(id: number) {
    const c = await api.get<Comprobante>(`/kardex/${id}/comprobante`);
    setDoc([c]);
  }

  function exportarCSV() {
    window.open(`${process.env.NEXT_PUBLIC_API_URL}/kardex/export`, '_blank');
  }

  return (
    <section className="pt-6">
      <div className="rounded-2xl border border-line bg-card p-5.5">
        <h2 className="text-base font-semibold text-navy">Movimientos — Kardex</h2>
        <p className="mb-4 text-[13px] text-muted">
          Formato Serlogin: cada traslado son dos líneas (Egreso − e Ingreso +). El acumulado es el saldo total del producto (Principal + Maleta).
        </p>

        <div className="mb-3.5 flex flex-wrap gap-2">
          {FILTROS.map((f) => (
            <button
              key={f.key}
              onClick={() => setTipo(f.key)}
              className={`cursor-pointer rounded-full border-[1.5px] px-3.5 py-1.5 text-[13px] font-semibold transition-colors duration-150 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-gold ${
                tipo === f.key ? 'border-navy bg-navy text-white' : 'border-line bg-white text-muted hover:border-navy hover:text-navy'
              }`}
            >
              {f.label}
            </button>
          ))}
        </div>

        <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Buscar por producto, documento u observación..." className="input mb-3.5" />

        <div className="mb-3.5 flex items-center gap-2.5">
          <Button small variant="ghost" onClick={exportarCSV}>
            Exportar Kardex CSV
          </Button>
          <span className="ml-auto text-xs text-muted">{total} movimientos</span>
        </div>

        <div className="max-h-[560px] overflow-auto rounded-lg border border-line">
          <table className="w-full text-[13px]">
            <thead className="sticky top-0 bg-navy text-white">
              <tr>
                {['Fecha', 'Tipo Movimiento', 'Signo', 'Documento', 'Cód. Bod.', 'Bodega', 'Cant.', 'Valor', 'Producto', 'Acum.', 'Observación', ''].map((h) => (
                  <th key={h} className="px-3 py-2.5 text-left text-[11px] uppercase tracking-wide">
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {filas.length === 0 ? (
                <tr>
                  <td colSpan={12} className="p-10 text-center text-muted">
                    Sin movimientos. Registrá una compra, traslado u orden.
                  </td>
                </tr>
              ) : (
                filas.map((m) => (
                  <tr key={m.id} className="border-b border-line">
                    <td className="px-3 py-2">{m.fecha}</td>
                    <td className="px-3 py-2">
                      <Pill tone={PILL_TONE[m.tipo] || 'vac'}>{m.tipo}</Pill>
                    </td>
                    <td className="px-3 py-2 text-center">
                      <span className={`text-[15px] font-extrabold ${m.signo === '+' ? 'text-green' : 'text-red'}`}>
                        {m.signo === '+' ? '+' : '−'}
                      </span>
                    </td>
                    <td className="px-3 py-2">{m.documento}</td>
                    <td className="px-3 py-2 text-center">{m.codigoBodega}</td>
                    <td className="px-3 py-2 text-xs">{m.bodega}</td>
                    <td className="px-3 py-2 text-center font-semibold">{m.cantidad.toFixed(2)}</td>
                    <td className="px-3 py-2 text-center font-semibold">{m.valor.toFixed(2)}</td>
                    <td className="px-3 py-2">{m.producto}</td>
                    <td className="px-3 py-2 text-center font-semibold">{m.acumulado.toFixed(2)}</td>
                    <td className="px-3 py-2 text-xs">{m.observacion}</td>
                    <td className="px-3 py-2">
                      {m.tipo !== 'Ajuste' && (
                        <Button small variant="ghost" onClick={() => verComprobante(m.id)}>
                          Ver
                        </Button>
                      )}
                    </td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
      </div>

      <ComprobanteModal docs={doc} onClose={() => setDoc(null)} />
    </section>
  );
}

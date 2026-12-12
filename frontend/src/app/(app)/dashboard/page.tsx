'use client';

import { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { api } from '@/lib/api';
import { money } from '@/lib/format';
import { DashboardData } from '@/lib/types';
import { Kpi } from '@/components/ui/Kpi';
import { Pill } from '@/components/ui/Pill';
import { Button } from '@/components/ui/Button';
import { Skeleton } from '@/components/ui/Skeleton';

export default function DashboardPage() {
  const [data, setData] = useState<DashboardData | null>(null);
  const router = useRouter();

  useEffect(() => {
    api.get<DashboardData>('/dashboard').then(setData);
  }, []);

  if (!data) {
    return (
      <section className="pt-6">
        <div className="mb-6 grid grid-cols-[repeat(auto-fit,minmax(155px,1fr))] gap-3.5">
          {Array.from({ length: 6 }).map((_, i) => (
            <Skeleton key={i} className="h-[88px]" />
          ))}
        </div>
        <div className="grid gap-5 md:grid-cols-2">
          <Skeleton className="h-[420px]" />
          <Skeleton className="h-[420px]" />
        </div>
      </section>
    );
  }

  const { kpis, reposicion, atencion } = data;

  return (
    <section className="pt-6">
      <div className="mb-6 grid grid-cols-[repeat(auto-fit,minmax(155px,1fr))] gap-3.5">
        <Kpi label="Productos" value={kpis.productos} />
        <Kpi label="Stock total (u)" value={kpis.stockTotal} />
        <Kpi label="Valor inventario" value={money(kpis.valorInventario)} tone="blue" />
        <Kpi label="Bajo mínimo" value={kpis.bajoMinimo} tone={kpis.bajoMinimo > 0 ? 'warn' : 'default'} />
        <Kpi label="Maletas negativas" value={kpis.maletasNegativas} tone={kpis.maletasNegativas > 0 ? 'danger' : 'default'} />
        <Kpi label="Maletas vacías" value={kpis.maletasVacias} tone={kpis.maletasVacias > 0 ? 'warn' : 'default'} />
      </div>

      <div className="grid gap-5 md:grid-cols-2">
        <div className="rounded-2xl border border-line bg-card p-5">
          <h2 className="text-base font-semibold text-navy">Reposición — comprar pronto</h2>
          <p className="mb-4 text-[13px] text-muted">Productos por debajo del stock mínimo.</p>
          <div className="max-h-[340px] overflow-auto rounded-lg border border-line">
            <table className="w-full text-[13px]">
              <thead className="sticky top-0 bg-navy text-white">
                <tr>
                  {['Producto', 'Total', 'Mín.', 'Faltan'].map((h) => (
                    <th key={h} className="px-3 py-2.5 text-left text-[11px] uppercase tracking-wide">
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {reposicion.length === 0 ? (
                  <tr>
                    <td colSpan={4} className="p-10 text-center text-muted">
                      Nada por reponer. Definí stock mínimo en Inventario.
                    </td>
                  </tr>
                ) : (
                  reposicion.map((r) => (
                    <tr key={r.productoId} className="border-b border-line">
                      <td className="px-3 py-2">{r.producto}</td>
                      <td className="px-3 py-2 text-center font-semibold">{r.total}</td>
                      <td className="px-3 py-2 text-center font-semibold">{r.min}</td>
                      <td className="px-3 py-2 text-center font-semibold text-amber">{r.faltan}</td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          </div>
        </div>

        <div className="rounded-2xl border border-line bg-card p-5">
          <h2 className="text-base font-semibold text-navy">Maletas en negativo o vacías</h2>
          <p className="mb-4 text-[13px] text-muted">Descuadres o maletas vacías con respaldo en Principal.</p>
          <div className="max-h-[340px] overflow-auto rounded-lg border border-line">
            <table className="w-full text-[13px]">
              <thead className="sticky top-0 bg-navy text-white">
                <tr>
                  {['Producto', 'Princ.', 'Maleta', 'Estado', ''].map((h) => (
                    <th key={h} className="px-3 py-2.5 text-left text-[11px] uppercase tracking-wide">
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {atencion.length === 0 ? (
                  <tr>
                    <td colSpan={5} className="p-10 text-center text-muted">
                      Todo en orden.
                    </td>
                  </tr>
                ) : (
                  atencion.map((a) => (
                    <tr key={a.productoId} className="border-b border-line">
                      <td className="px-3 py-2">{a.producto}</td>
                      <td className="px-3 py-2 text-center font-semibold">{a.principal}</td>
                      <td className="px-3 py-2 text-center font-semibold">{a.maleta}</td>
                      <td className="px-3 py-2">
                        <Pill tone={a.estado === 'NEGATIVO' ? 'neg' : 'vac'} />
                      </td>
                      <td className="px-3 py-2">
                        {a.principal > 0 ? (
                          <Button
                            small
                            variant="gold"
                            onClick={() => router.push(`/traslados?productoId=${a.productoId}`)}
                          >
                            Trasladar
                          </Button>
                        ) : (
                          <span className="text-xs text-muted">Sin respaldo</span>
                        )}
                      </td>
                    </tr>
                  ))
                )}
              </tbody>
            </table>
          </div>
        </div>
      </div>
    </section>
  );
}

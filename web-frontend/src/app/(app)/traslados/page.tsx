'use client';

import { Suspense, useEffect, useMemo, useState } from 'react';
import { useSearchParams } from 'next/navigation';
import { api, ApiError } from '@/lib/api';
import { InventarioFila } from '@/lib/types';
import { Button } from '@/components/ui/Button';
import { StockBox } from '@/components/ui/StockBox';
import { ComprobanteModal } from '@/components/comprobante/ComprobanteModal';
import { Comprobante } from '@/components/comprobante/ComprobanteImprimible';
import { useToast } from '@/context/ToastContext';

interface TrasladoResponse {
  documentoEgreso: string;
  documentoIngreso: string;
  comprobantes: Comprobante[];
}

export default function TrasladoPage() {
  return (
    <Suspense fallback={null}>
      <TrasladoForm />
    </Suspense>
  );
}

function TrasladoForm() {
  const { toast } = useToast();
  const searchParams = useSearchParams();
  const [productos, setProductos] = useState<InventarioFila[]>([]);
  const [productoId, setProductoId] = useState<number | ''>('');
  const [cantidad, setCantidad] = useState(1);
  const [responsable, setResponsable] = useState('');
  const [observacion, setObservacion] = useState('');
  const [docs, setDocs] = useState<Comprobante[] | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    api.get<InventarioFila[]>('/inventario').then((rows) => {
      setProductos(rows);
      const fromQuery = searchParams.get('productoId');
      if (fromQuery) setProductoId(Number(fromQuery));
    });
  }, [searchParams]);

  const producto = useMemo(() => productos.find((p) => p.productoId === productoId), [productos, productoId]);

  async function handleSubmit() {
    if (!producto || cantidad <= 0) return;
    setSaving(true);
    try {
      const resultado = await api.post<TrasladoResponse>('/traslados', {
        productoId: producto.productoId,
        cantidad,
        responsable,
        observacion,
      });
      setDocs(resultado.comprobantes);
      toast('Traslado hecho: egreso e ingreso generados');
      setCantidad(1);
      setObservacion('');
      const rows = await api.get<InventarioFila[]>('/inventario');
      setProductos(rows);
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'No se pudo registrar el traslado', true);
    } finally {
      setSaving(false);
    }
  }

  return (
    <section className="pt-6">
      <div className="rounded-2xl border border-line bg-card p-5.5">
        <h2 className="text-base font-semibold text-navy">Traslado Principal → Maleta</h2>
        <p className="mb-4 text-[13px] text-muted">
          Genera automáticamente un <b>Egreso de Principal (−)</b> y un <b>Ingreso a Maleta (+)</b> con sus comprobantes.
        </p>

        <div className="grid gap-3 sm:grid-cols-[2fr_1fr_1fr]">
          <Field label="Producto">
            <select
              value={productoId}
              onChange={(e) => setProductoId(Number(e.target.value))}
              className="w-full rounded-md border-[1.5px] border-line px-3 py-2.5 text-sm"
            >
              <option value="">Seleccioná un producto…</option>
              {productos.map((p) => (
                <option key={p.productoId} value={p.productoId}>
                  {p.producto} — {p.marca} [{p.codigo}]
                </option>
              ))}
            </select>
          </Field>
          <Field label="Cantidad">
            <input
              type="number"
              min={1}
              value={cantidad}
              onChange={(e) => setCantidad(Number(e.target.value))}
              className="w-full rounded-md border-[1.5px] border-line px-3 py-2.5 text-sm"
            />
          </Field>
          <Field label="Responsable">
            <input
              value={responsable}
              onChange={(e) => setResponsable(e.target.value)}
              placeholder="Quién traslada"
              className="w-full rounded-md border-[1.5px] border-line px-3 py-2.5 text-sm"
            />
          </Field>
        </div>

        <Field label="Observación" className="mt-3.5">
          <input
            value={observacion}
            onChange={(e) => setObservacion(e.target.value)}
            placeholder="Ej: para mantenimiento en San Isidro"
            className="w-full rounded-md border-[1.5px] border-line px-3 py-2.5 text-sm"
          />
        </Field>

        {producto &&
          cantidad > 0 &&
          (cantidad > producto.principal ? (
            <StockBox tone="no">
              <b>No se puede.</b> Principal: <b>{producto.principal}</b> · pedido: <b>{cantidad}</b>.
            </StockBox>
          ) : (
            <StockBox tone="ok">
              <b>Listo.</b> Se generará Egreso 377 e Ingreso 385. Principal: {producto.principal}→
              <b>{producto.principal - cantidad}</b> · Maleta: {producto.maleta}→<b>{producto.maleta + cantidad}</b>.
            </StockBox>
          ))}

        <div className="mt-4 flex justify-end">
          <Button
            variant="gold"
            disabled={!producto || cantidad <= 0 || cantidad > producto.principal || saving}
            onClick={handleSubmit}
          >
            Registrar traslado y generar comprobantes
          </Button>
        </div>
      </div>

      <ComprobanteModal docs={docs} onClose={() => setDocs(null)} />
    </section>
  );
}

function Field({ label, children, className = '' }: { label: string; children: React.ReactNode; className?: string }) {
  return (
    <div className={className}>
      <label className="mb-1.5 block text-xs font-bold uppercase tracking-wide text-navy">{label}</label>
      {children}
    </div>
  );
}

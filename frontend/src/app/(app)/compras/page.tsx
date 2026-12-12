'use client';

import { useEffect, useMemo, useState } from 'react';
import { api, ApiError } from '@/lib/api';
import { money, today } from '@/lib/format';
import { Producto } from '@/lib/types';
import { Button } from '@/components/ui/Button';
import { StockBox } from '@/components/ui/StockBox';
import { Pill } from '@/components/ui/Pill';
import { ComprobanteModal } from '@/components/comprobante/ComprobanteModal';
import { Comprobante } from '@/components/comprobante/ComprobanteImprimible';
import { useToast } from '@/context/ToastContext';

const CATEGORIAS = ['REPUESTO', 'HERRAMIENTAS', 'ACCESORIOS', 'LUBRICANTES', 'EQUIPOS ELECTRONICOS', 'SPRAY', 'TORNILLERIA', 'MOTOCICLETA', 'NO DEFINIDO'];

interface LineaCarrito {
  codigo: string;
  producto: string;
  cantidad: number;
  costoUnitario: number;
  esNuevo?: boolean;
  nombreSiNuevo?: string;
  categoriaSiNuevo?: string;
  marcaSiNuevo?: string;
  pvpSiNuevo?: number;
}

interface CompraResponse {
  factura: string;
  comprobante: Comprobante;
}

export default function ComprasPage() {
  const { toast } = useToast();
  const [productos, setProductos] = useState<Producto[]>([]);
  const [factura, setFactura] = useState('');
  const [proveedor, setProveedor] = useState('');
  const [fecha, setFecha] = useState(today());
  const [observacion, setObservacion] = useState('');

  const [busqueda, setBusqueda] = useState('');
  const [cantidad, setCantidad] = useState(1);
  const [costo, setCosto] = useState('');
  const [nuevoNombre, setNuevoNombre] = useState('');
  const [nuevoCategoria, setNuevoCategoria] = useState(CATEGORIAS[0]);
  const [nuevoMarca, setNuevoMarca] = useState('');
  const [nuevoPvp, setNuevoPvp] = useState('');

  const [carrito, setCarrito] = useState<LineaCarrito[]>([]);
  const [doc, setDoc] = useState<Comprobante[] | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    api.get<Producto[]>('/productos').then(setProductos);
  }, []);

  const existente = useMemo(
    () => productos.find((p) => p.codigo.toLowerCase() === busqueda.trim().toLowerCase()),
    [productos, busqueda]
  );
  const esNuevo = busqueda.trim().length > 0 && !existente;

  function agregar() {
    if (!busqueda.trim() || cantidad <= 0) return toast('Indicá producto y cantidad', true);

    if (existente) {
      setCarrito((c) => [
        ...c,
        { codigo: existente.codigo, producto: existente.nombre, cantidad, costoUnitario: Number(costo) || 0 },
      ]);
    } else {
      if (!nuevoNombre.trim()) return toast('Poné el nombre del producto nuevo', true);
      setCarrito((c) => [
        ...c,
        {
          codigo: busqueda.trim(),
          producto: nuevoNombre.trim(),
          cantidad,
          costoUnitario: Number(costo) || 0,
          esNuevo: true,
          nombreSiNuevo: nuevoNombre.trim(),
          categoriaSiNuevo: nuevoCategoria,
          marcaSiNuevo: nuevoMarca.trim() || 'NO DEFINIDO',
          pvpSiNuevo: Number(nuevoPvp) || 0,
        },
      ]);
    }

    setBusqueda('');
    setCantidad(1);
    setCosto('');
    setNuevoNombre('');
    setNuevoMarca('');
    setNuevoPvp('');
  }

  const total = carrito.reduce((acc, l) => acc + l.cantidad * l.costoUnitario, 0);

  async function confirmar() {
    if (!carrito.length) return;
    setSaving(true);
    try {
      const resultado = await api.post<CompraResponse>('/compras', {
        factura: factura || undefined,
        proveedor,
        fecha,
        observacion: observacion || proveedor,
        lineas: carrito.map((l) => ({
          codigo: l.codigo,
          cantidad: l.cantidad,
          costoUnitario: l.costoUnitario,
          nombreSiNuevo: l.nombreSiNuevo,
          categoriaSiNuevo: l.categoriaSiNuevo,
          marcaSiNuevo: l.marcaSiNuevo,
          pvpSiNuevo: l.pvpSiNuevo,
        })),
      });
      setDoc([resultado.comprobante]);
      toast('Compra registrada e ingresada a Principal');
      setCarrito([]);
      setFactura('');
      setProveedor('');
      setObservacion('');
      const refreshed = await api.get<Producto[]>('/productos');
      setProductos(refreshed);
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'No se pudo registrar la compra', true);
    } finally {
      setSaving(false);
    }
  }

  return (
    <section className="pt-6">
      <div className="rounded-2xl border border-line bg-card p-5.5">
        <h2 className="text-base font-semibold text-navy">Registrar compra · Factura de Compra (+)</h2>
        <p className="mb-4 text-[13px] text-muted">
          El stock entra a <b>PRINCIPAL</b>. Si el código no existe, se crea el producto.
        </p>

        <div className="grid gap-3 sm:grid-cols-3">
          <Field label="No. Factura">
            <input value={factura} onChange={(e) => setFactura(e.target.value)} placeholder="auto si lo dejás vacío" className="input" />
          </Field>
          <Field label="Proveedor">
            <input value={proveedor} onChange={(e) => setProveedor(e.target.value)} placeholder="Proveedor" className="input" />
          </Field>
          <Field label="Fecha">
            <input type="date" value={fecha} onChange={(e) => setFecha(e.target.value)} className="input" />
          </Field>
        </div>

        <div className="mt-3.5 grid gap-3 sm:grid-cols-4">
          <Field label="Producto (código o nombre)" className="sm:col-span-2">
            <input value={busqueda} onChange={(e) => setBusqueda(e.target.value)} placeholder="Buscá o escribí un código nuevo" className="input" />
          </Field>
          <Field label="Cantidad">
            <input type="number" min={1} value={cantidad} onChange={(e) => setCantidad(Number(e.target.value))} className="input" />
          </Field>
          <Field label="Costo unit.">
            <input type="number" min={0} step="0.01" value={costo} onChange={(e) => setCosto(e.target.value)} placeholder="0.00" className="input" />
          </Field>
        </div>

        {esNuevo && (
          <div className="mt-3.5 rounded-lg border border-[#B8D6E8] bg-blue-bg p-4">
            <div className="mb-2.5 text-xs font-bold text-blue">⊕ CÓDIGO NUEVO — se creará este producto</div>
            <div className="grid gap-3 sm:grid-cols-4">
              <Field label="Nombre" className="sm:col-span-2">
                <input value={nuevoNombre} onChange={(e) => setNuevoNombre(e.target.value)} placeholder="Ej: FILTRO DE AIRE XTZ125" className="input" />
              </Field>
              <Field label="Categoría">
                <select value={nuevoCategoria} onChange={(e) => setNuevoCategoria(e.target.value)} className="input">
                  {CATEGORIAS.map((c) => (
                    <option key={c} value={c}>
                      {c}
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="Marca">
                <input value={nuevoMarca} onChange={(e) => setNuevoMarca(e.target.value)} placeholder="NO DEFINIDO" className="input" />
              </Field>
              <Field label="PVP">
                <input type="number" min={0} step="0.01" value={nuevoPvp} onChange={(e) => setNuevoPvp(e.target.value)} placeholder="0.00" className="input" />
              </Field>
            </div>
          </div>
        )}

        {existente && !esNuevo && (
          <StockBox tone="info">
            <b>{existente.nombre}</b> [{existente.codigo}]
          </StockBox>
        )}

        <Field label="Observación" className="mt-3.5">
          <input value={observacion} onChange={(e) => setObservacion(e.target.value)} placeholder="Ej: Ingresado por Mailyn para moto de Pedernales" className="input" />
        </Field>

        <div className="mt-4 flex justify-end">
          <Button variant="blue" onClick={agregar}>
            Agregar a la compra
          </Button>
        </div>
      </div>

      {carrito.length > 0 && (
        <div className="mt-5 rounded-2xl border border-line bg-card p-5.5">
          <h2 className="mb-3 text-base font-semibold text-navy">Detalle de la compra</h2>
          <div className="overflow-auto rounded-lg border border-line">
            <table className="w-full text-[13px]">
              <thead className="bg-navy text-white">
                <tr>
                  {['Código', 'Producto', 'Cant.', 'Costo u.', 'Subtotal', ''].map((h) => (
                    <th key={h} className="px-3 py-2.5 text-left text-[11px] uppercase tracking-wide">
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {carrito.map((l, i) => (
                  <tr key={i} className="border-b border-line">
                    <td className="px-3 py-2">
                      {l.codigo} {l.esNuevo && <Pill tone="buy" />}
                    </td>
                    <td className="px-3 py-2">{l.producto}</td>
                    <td className="px-3 py-2 text-center font-semibold">{l.cantidad}</td>
                    <td className="px-3 py-2 text-center font-semibold">{l.costoUnitario ? money(l.costoUnitario) : '—'}</td>
                    <td className="px-3 py-2 text-center font-semibold">{l.costoUnitario ? money(l.cantidad * l.costoUnitario) : '—'}</td>
                    <td className="px-3 py-2">
                      <Button small variant="ghost" onClick={() => setCarrito((c) => c.filter((_, idx) => idx !== i))}>
                        Quitar
                      </Button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <div className="mt-4 flex items-center gap-2.5">
            <span className="text-xs text-muted">{total ? `Total: ${money(total)}` : ''}</span>
            <Button variant="ghost" onClick={() => setCarrito([])}>
              Vaciar
            </Button>
            <Button variant="blue" className="ml-auto" disabled={saving} onClick={confirmar}>
              Confirmar compra
            </Button>
          </div>
        </div>
      )}

      <ComprobanteModal docs={doc} onClose={() => setDoc(null)} />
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

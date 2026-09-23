'use client';

import { useEffect, useMemo, useState } from 'react';
import { api, ApiError } from '@/lib/api';
import { today } from '@/lib/format';
import { InventarioFila } from '@/lib/types';
import { Button } from '@/components/ui/Button';
import { StockBox } from '@/components/ui/StockBox';
import { ComprobanteModal } from '@/components/comprobante/ComprobanteModal';
import { Comprobante } from '@/components/comprobante/ComprobanteImprimible';
import { useToast } from '@/context/ToastContext';

// ── Semáforo de llanta (RF-29) ───────────────────────────
function alertaLlanta(mm: number | '') {
  if (mm === '' || mm === null) return null;
  if (mm <= 2) return 'red';
  if (mm <= 4) return 'amber';
  return 'green';
}
function BadgeLlanta({ mm }: { mm: number | '' }) {
  const a = alertaLlanta(mm);
  if (!a) return null;
  const cfg = {
    red: { bg: 'bg-red-bg border-red', text: 'text-red', label: 'CAMBIO INMEDIATO ≤2mm' },
    amber: { bg: 'bg-amber-bg border-amber', text: 'text-amber', label: 'PROGRAMAR CAMBIO 3–4mm' },
    green: { bg: 'bg-green-bg border-green', text: 'text-green', label: 'OK' },
  }[a];
  return (
    <span className={`ml-2 rounded-full border px-2 py-0.5 text-[10px] font-bold uppercase tracking-wide ${cfg.bg} ${cfg.text}`}>
      {cfg.label}
    </span>
  );
}

// ── Subcomponentes ───────────────────────────────────────
function Field({ label, children, className = '', required }: { label: string; children: React.ReactNode; className?: string; required?: boolean }) {
  return (
    <div className={className}>
      <label className="mb-1.5 flex items-center gap-1 text-xs font-bold uppercase tracking-wide text-navy">
        {label}
        {required && <span className="text-red">*</span>}
      </label>
      {children}
    </div>
  );
}

function CheckItem({ label, checked, onChange, disabled }: { label: string; checked: boolean; onChange: (v: boolean) => void; disabled?: boolean }) {
  return (
    <label className={`flex cursor-pointer items-center gap-2.5 rounded-lg border px-3 py-2.5 text-sm transition-colors ${checked ? 'border-green bg-green-bg text-green' : 'border-line bg-white text-ink hover:border-muted'} ${disabled ? 'opacity-60' : ''}`}>
      <input type="checkbox" className="h-4 w-4 accent-[#1e8449]" checked={checked} onChange={(e) => !disabled && onChange(e.target.checked)} />
      <span className="font-medium">{label}</span>
    </label>
  );
}

function SectionHeader({ step, title, subtitle }: { step: string; title: string; subtitle?: string }) {
  return (
    <div className="mb-4 flex items-start gap-3">
      <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-navy text-xs font-bold text-gold">{step}</span>
      <div>
        <h3 className="text-sm font-bold uppercase tracking-wide text-navy">{title}</h3>
        {subtitle && <p className="text-[12px] text-muted">{subtitle}</p>}
      </div>
    </div>
  );
}

// ── Tipos ────────────────────────────────────────────────
interface LineaOrden { productoId: number; codigo: string; producto: string; cantidad: number; maletaAntes: number }
interface OrdenResponse { numero: string; comprobante: Comprobante }

// ── Página principal ─────────────────────────────────────
export default function OrdenesPage() {
  const { toast } = useToast();
  const [productos, setProductos] = useState<InventarioFila[]>([]);
  const [saving, setSaving] = useState(false);
  const [doc, setDoc] = useState<Comprobante[] | null>(null);

  // 1 · Identificación
  const [placa, setPlaca] = useState('');
  const [fecha, setFecha] = useState(today());
  const [km, setKm] = useState('');
  const [tecnico, setTecnico] = useState('');

  // 2 · Servicios fijos (marcados por defecto)
  const [svFiltroAire, setSvFiltroAire] = useState(true);
  const [svLubricCadena, setSvLubricCadena] = useState(true);
  const [svFrenoDelantero, setSvFrenoDelantero] = useState(true);
  const [svFrenoTrasero, setSvFrenoTrasero] = useState(true);
  const [svEngraseGeneral, setSvEngraseGeneral] = useState(true);

  // 3 · Mediciones
  const [medMmDelantera, setMedMmDelantera] = useState<number | ''>('');
  const [medMmTrasera, setMedMmTrasera] = useState<number | ''>('');
  const [medBateria, setMedBateria] = useState<number | ''>('');
  const [medCompresion, setMedCompresion] = useState<number | ''>('');
  const [medBujia, setMedBujia] = useState<number | ''>('');

  // 4 · Servicios variables
  const [svCambioAceite, setSvCambioAceite] = useState(false);
  const [svTipoAceite, setSvTipoAceite] = useState('');
  const [svCambioTubo, setSvCambioTubo] = useState(false);
  const [svLlantaDelantera, setSvLlantaDelantera] = useState(false);
  const [svLlantaTrasera, setSvLlantaTrasera] = useState(false);
  const [svKitArrastre, setSvKitArrastre] = useState(false);

  // 5 · Repuestos
  const [productoId, setProductoId] = useState<number | ''>('');
  const [cantidad, setCantidad] = useState(1);
  const [carrito, setCarrito] = useState<LineaOrden[]>([]);

  // 6 · Evidencia y cierre
  const [fotoOdometroUrl, setFotoOdometroUrl] = useState('');
  const [fotoAdicionalUrl, setFotoAdicionalUrl] = useState('');
  const [observacion, setObservacion] = useState('');
  const [llantaPendiente, setLlantaPendiente] = useState(false);

  useEffect(() => {
    api.get<InventarioFila[]>('/inventario').then(setProductos);
  }, []);

  const producto = useMemo(() => productos.find((p) => p.productoId === productoId), [productos, productoId]);
  const enCarrito = useMemo(() => carrito.filter((l) => l.productoId === productoId).reduce((s, l) => s + l.cantidad, 0), [carrito, productoId]);
  const disponible = producto ? producto.maleta - enCarrito : 0;
  const puedeAgregar = !!producto && cantidad > 0 && cantidad <= disponible;

  function agregar() {
    if (!producto || !puedeAgregar) return toast('Supera el stock de maleta', true);
    setCarrito((c) => [...c, { productoId: producto.productoId, codigo: producto.codigo, producto: producto.producto, cantidad, maletaAntes: producto.maleta }]);
    setCantidad(1);
    setProductoId('');
  }

  function resetForm() {
    setPlaca(''); setFecha(today()); setKm(''); setTecnico('');
    setSvFiltroAire(true); setSvLubricCadena(true); setSvFrenoDelantero(true); setSvFrenoTrasero(true); setSvEngraseGeneral(true);
    setMedMmDelantera(''); setMedMmTrasera(''); setMedBateria(''); setMedCompresion(''); setMedBujia('');
    setSvCambioAceite(false); setSvTipoAceite(''); setSvCambioTubo(false); setSvLlantaDelantera(false); setSvLlantaTrasera(false); setSvKitArrastre(false);
    setCarrito([]); setProductoId(''); setCantidad(1);
    setFotoOdometroUrl(''); setFotoAdicionalUrl(''); setObservacion(''); setLlantaPendiente(false);
  }

  async function confirmar() {
    if (!placa) return toast('La placa es obligatoria', true);
    if (!tecnico) return toast('El técnico es obligatorio', true);
    if (!km) return toast('El KM del odómetro es obligatorio', true);
    setSaving(true);
    try {
      const resultado = await api.post<OrdenResponse>('/ordenes', {
        placa, fecha, km: Number(km), tecnico,
        svFiltroAire, svLubricCadena, svFrenoDelantero, svFrenoTrasero, svEngraseGeneral,
        medMmDelantera: medMmDelantera !== '' ? medMmDelantera : undefined,
        medMmTrasera: medMmTrasera !== '' ? medMmTrasera : undefined,
        medBateria: medBateria !== '' ? medBateria : undefined,
        medCompresion: medCompresion !== '' ? medCompresion : undefined,
        medBujia: medBujia !== '' ? medBujia : undefined,
        svCambioAceite, svTipoAceite: svCambioAceite ? svTipoAceite : undefined,
        svCambioTubo, svLlantaDelantera, svLlantaTrasera, svKitArrastre,
        lineas: carrito.map((l) => ({ productoId: l.productoId, cantidad: l.cantidad })),
        fotoOdometroUrl: fotoOdometroUrl || undefined,
        fotoAdicionalUrl: fotoAdicionalUrl || undefined,
        observacion: observacion || placa,
        llantaPendienteConductor: llantaPendiente,
      });
      setDoc([resultado.comprobante]);
      toast('Orden de trabajo registrada');
      resetForm();
      const refreshed = await api.get<InventarioFila[]>('/inventario');
      setProductos(refreshed);
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'No se pudo registrar la orden', true);
    } finally {
      setSaving(false);
    }
  }

  return (
    <section className="space-y-5 pt-6">

      {/* ══════════════════════════════════════════════
          SECCIÓN 1 · IDENTIFICACIÓN
      ══════════════════════════════════════════════ */}
      <div className="rounded-2xl border border-line bg-card p-5.5">
        <SectionHeader step="1" title="Identificación" subtitle="Todos los campos son obligatorios para registrar la orden" />
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          <Field label="Placa del vehículo" required>
            <input value={placa} onChange={(e) => setPlaca(e.target.value.toUpperCase())} placeholder="ABC-1234" className="input uppercase" />
          </Field>
          <Field label="Fecha del servicio" required>
            <input type="date" value={fecha} onChange={(e) => setFecha(e.target.value)} className="input" />
          </Field>
          <Field label="KM del odómetro" required>
            <input type="number" min={0} value={km} onChange={(e) => setKm(e.target.value)} placeholder="14500" className="input" />
          </Field>
          <Field label="Técnico responsable" required>
            <input value={tecnico} onChange={(e) => setTecnico(e.target.value)} placeholder="Nombre completo" className="input" />
          </Field>
        </div>
      </div>

      {/* ══════════════════════════════════════════════
          SECCIÓN 2 · SERVICIOS FIJOS
      ══════════════════════════════════════════════ */}
      <div className="rounded-2xl border border-line bg-card p-5.5">
        <SectionHeader step="2" title="Servicios fijos" subtitle="Se realizan en cada mantenimiento — marcados por defecto" />
        <div className="grid gap-2.5 sm:grid-cols-2 lg:grid-cols-3">
          <CheckItem label="Limpieza de filtro de aire" checked={svFiltroAire} onChange={setSvFiltroAire} />
          <CheckItem label="Lubricación de cadena" checked={svLubricCadena} onChange={setSvLubricCadena} />
          <CheckItem label="Revisión de frenos delantero" checked={svFrenoDelantero} onChange={setSvFrenoDelantero} />
          <CheckItem label="Revisión de frenos trasero" checked={svFrenoTrasero} onChange={setSvFrenoTrasero} />
          <CheckItem label="Engrase general" checked={svEngraseGeneral} onChange={setSvEngraseGeneral} />
        </div>
      </div>

      {/* ══════════════════════════════════════════════
          SECCIÓN 3 · MEDICIONES
      ══════════════════════════════════════════════ */}
      <div className="rounded-2xl border border-line bg-card p-5.5">
        <SectionHeader step="3" title="Mediciones" subtitle="Registra las lecturas del vehículo con sus instrumentos de campo" />
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">

          {/* Llantas con semáforo */}
          <div>
            <label className="mb-1.5 flex flex-wrap items-center gap-1 text-xs font-bold uppercase tracking-wide text-navy">
              MM llanta delantera
              <BadgeLlanta mm={medMmDelantera} />
            </label>
            <input type="number" step="0.1" min={0} value={medMmDelantera} onChange={(e) => setMedMmDelantera(e.target.value === '' ? '' : Number(e.target.value))} placeholder="ej. 3.5" className="input" />
          </div>
          <div>
            <label className="mb-1.5 flex flex-wrap items-center gap-1 text-xs font-bold uppercase tracking-wide text-navy">
              MM llanta trasera
              <BadgeLlanta mm={medMmTrasera} />
            </label>
            <input type="number" step="0.1" min={0} value={medMmTrasera} onChange={(e) => setMedMmTrasera(e.target.value === '' ? '' : Number(e.target.value))} placeholder="ej. 4.0" className="input" />
          </div>

          <Field label="Batería (V) — ref. 12.5V">
            <input type="number" step="0.1" value={medBateria} onChange={(e) => setMedBateria(e.target.value === '' ? '' : Number(e.target.value))} placeholder="12.5" className="input" />
          </Field>
          <Field label="Compresión (PSI) — ref. 120–160">
            <input type="number" value={medCompresion} onChange={(e) => setMedCompresion(e.target.value === '' ? '' : Number(e.target.value))} placeholder="140" className="input" />
          </Field>
          <Field label="Bujía (Ω)">
            <input type="number" value={medBujia} onChange={(e) => setMedBujia(e.target.value === '' ? '' : Number(e.target.value))} placeholder="5000" className="input" />
          </Field>
        </div>

        {/* Alertas de llanta activas */}
        {(alertaLlanta(medMmDelantera) === 'red' || alertaLlanta(medMmTrasera) === 'red') && (
          <div className="mt-3 rounded-lg border border-[#F2BDB6] bg-red-bg px-4 py-2.5 text-sm font-medium text-red">
            Llanta(s) con banda ≤2mm — requieren cambio inmediato.
          </div>
        )}
        {(alertaLlanta(medMmDelantera) === 'amber' || alertaLlanta(medMmTrasera) === 'amber') &&
         alertaLlanta(medMmDelantera) !== 'red' && alertaLlanta(medMmTrasera) !== 'red' && (
          <div className="mt-3 rounded-lg border border-amber bg-amber-bg px-4 py-2.5 text-sm font-medium text-amber">
            Llanta(s) con banda 3–4mm — programar cambio próximamente.
          </div>
        )}
      </div>

      {/* ══════════════════════════════════════════════
          SECCIÓN 4 · SERVICIOS VARIABLES
      ══════════════════════════════════════════════ */}
      <div className="rounded-2xl border border-line bg-card p-5.5">
        <SectionHeader step="4" title="Servicios variables" subtitle="Marcar solo los que se realizan en esta visita" />
        <div className="grid gap-2.5 sm:grid-cols-2 lg:grid-cols-3">
          <CheckItem label="Cambio de aceite" checked={svCambioAceite} onChange={setSvCambioAceite} />
          <CheckItem label="Cambio de tubo" checked={svCambioTubo} onChange={setSvCambioTubo} />
          <CheckItem label="Cambio de llanta delantera" checked={svLlantaDelantera} onChange={setSvLlantaDelantera} />
          <CheckItem label="Cambio de llanta trasera" checked={svLlantaTrasera} onChange={setSvLlantaTrasera} />
          <CheckItem label="Kit de arrastre (piñón + corona + cadena)" checked={svKitArrastre} onChange={setSvKitArrastre} />
        </div>
        {svCambioAceite && (
          <Field label="Tipo de aceite utilizado" className="mt-3 max-w-xs">
            <input value={svTipoAceite} onChange={(e) => setSvTipoAceite(e.target.value)} placeholder="ej. 10W40 NAPA" className="input" />
          </Field>
        )}
      </div>

      {/* ══════════════════════════════════════════════
          SECCIÓN 5 · REPUESTOS UTILIZADOS
      ══════════════════════════════════════════════ */}
      <div className="rounded-2xl border border-line bg-card p-5.5">
        <SectionHeader step="5" title="Repuestos utilizados" subtitle="Descuenta del inventario de la maleta del técnico" />
        <div className="grid gap-3 sm:grid-cols-4">
          <Field label="Repuesto" className="sm:col-span-2">
            <select value={productoId} onChange={(e) => setProductoId(Number(e.target.value))} className="input">
              <option value="">Seleccionar producto…</option>
              {productos.map((p) => (
                <option key={p.productoId} value={p.productoId}>
                  {p.producto} — {p.marca} [{p.codigo}] · Maleta: {p.maleta}
                </option>
              ))}
            </select>
          </Field>
          <Field label="Cantidad">
            <input type="number" min={1} value={cantidad} onChange={(e) => setCantidad(Number(e.target.value))} className="input" />
          </Field>
          <div className="flex items-end">
            <Button variant="gold" className="w-full" onClick={agregar} disabled={!puedeAgregar}>
              Agregar
            </Button>
          </div>
        </div>

        {producto && cantidad > 0 && (
          puedeAgregar
            ? <StockBox tone="ok" className="mt-3"><b>Disponible.</b> Maleta quedará en <b>{disponible - cantidad}</b>.</StockBox>
            : <StockBox tone="no" className="mt-3"><b>Stock insuficiente.</b> Maleta: <b>{disponible}</b> · Pedido: <b>{cantidad}</b></StockBox>
        )}

        {carrito.length > 0 && (
          <div className="mt-4 overflow-auto rounded-lg border border-line">
            <table className="w-full text-[13px]">
              <thead className="bg-navy text-white">
                <tr>
                  {['Código', 'Repuesto', 'Cant.', 'Maleta antes', ''].map((h) => (
                    <th key={h} className="px-3 py-2.5 text-left text-[11px] font-semibold uppercase tracking-wide">{h}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {carrito.map((l, i) => (
                  <tr key={i} className="border-b border-line last:border-0">
                    <td className="px-3 py-2 font-mono text-muted">{l.codigo}</td>
                    <td className="px-3 py-2 font-medium">{l.producto}</td>
                    <td className="px-3 py-2 text-center font-bold">{l.cantidad}</td>
                    <td className="px-3 py-2 text-center text-muted">{l.maletaAntes}</td>
                    <td className="px-3 py-2">
                      <Button small variant="ghost" onClick={() => setCarrito((c) => c.filter((_, idx) => idx !== i))}>Quitar</Button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      {/* ══════════════════════════════════════════════
          SECCIÓN 6 · EVIDENCIA Y CIERRE
      ══════════════════════════════════════════════ */}
      <div className="rounded-2xl border border-line bg-card p-5.5">
        <SectionHeader step="6" title="Evidencia y cierre" subtitle="La foto del odómetro es obligatoria para cerrar la orden" />
        <div className="grid gap-3 sm:grid-cols-2">
          <Field label="URL foto del odómetro" required>
            <input value={fotoOdometroUrl} onChange={(e) => setFotoOdometroUrl(e.target.value)} placeholder="https://drive.google.com/…" className="input" />
          </Field>
          <Field label="URL foto adicional (opcional)">
            <input value={fotoAdicionalUrl} onChange={(e) => setFotoAdicionalUrl(e.target.value)} placeholder="https://drive.google.com/…" className="input" />
          </Field>
          <Field label="Observaciones" className="sm:col-span-2">
            <textarea value={observacion} onChange={(e) => setObservacion(e.target.value)} rows={3} placeholder="Detalles adicionales del servicio realizado…" className="input resize-none" />
          </Field>
        </div>

        <label className="mt-3 flex cursor-pointer items-center gap-2.5 text-sm">
          <input type="checkbox" checked={llantaPendiente} onChange={(e) => setLlantaPendiente(e.target.checked)} className="h-4 w-4 accent-amber" />
          <span className="font-medium text-amber">Llanta pendiente por gestión del conductor</span>
        </label>

        {/* Resumen visual antes de confirmar */}
        <div className="mt-5 rounded-xl border border-line bg-bg p-4">
          <p className="mb-2 text-[11px] font-bold uppercase tracking-widest text-muted">Resumen de la orden</p>
          <div className="grid gap-1 text-[13px] text-ink sm:grid-cols-2">
            <span><b>Placa:</b> {placa || '—'}</span>
            <span><b>Técnico:</b> {tecnico || '—'}</span>
            <span><b>Fecha:</b> {fecha}</span>
            <span><b>KM:</b> {km || '—'}</span>
            <span><b>Repuestos:</b> {carrito.length} ítems</span>
            <span><b>Foto odómetro:</b> {fotoOdometroUrl ? '✓' : '—'}</span>
          </div>
        </div>

        <div className="mt-4 flex flex-wrap items-center gap-2.5">
          <Button variant="ghost" onClick={resetForm}>Limpiar todo</Button>
          <Button
            variant="navy"
            className="ml-auto min-w-[180px]"
            disabled={saving || !placa || !tecnico || !km}
            onClick={confirmar}
          >
            {saving ? 'Registrando…' : 'Confirmar y registrar orden'}
          </Button>
        </div>
      </div>

      <ComprobanteModal docs={doc} onClose={() => setDoc(null)} />
    </section>
  );
}

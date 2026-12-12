'use client';

import { useEffect, useMemo, useState } from 'react';
import { api, ApiError } from '@/lib/api';
import { money } from '@/lib/format';
import { InventarioFila } from '@/lib/types';
import { Pill } from '@/components/ui/Pill';
import { Button } from '@/components/ui/Button';
import { Modal } from '@/components/ui/Modal';
import { useToast } from '@/context/ToastContext';

const CATEGORIAS = ['REPUESTO', 'HERRAMIENTAS', 'ACCESORIOS', 'LUBRICANTES', 'EQUIPOS ELECTRONICOS', 'SPRAY', 'TORNILLERIA', 'MOTOCICLETA', 'NO DEFINIDO'];

const FILTROS: { key: InventarioFila['estado'] | 'all'; label: string }[] = [
  { key: 'all', label: 'Todos' },
  { key: 'neg', label: 'Negativos' },
  { key: 'vac', label: 'Maleta vacía' },
  { key: 'low', label: 'Bajo mínimo' },
  { key: 'ok', label: 'OK' },
];

export default function InventarioPage() {
  const { toast } = useToast();
  const [filas, setFilas] = useState<InventarioFila[]>([]);
  const [q, setQ] = useState('');
  const [filtro, setFiltro] = useState<InventarioFila['estado'] | 'all'>('all');
  const [editando, setEditando] = useState<{ productoId: number; campo: 'principal' | 'maleta' | 'min' | 'pvp' } | null>(null);
  const [valorEdit, setValorEdit] = useState('');
  const [modalNuevo, setModalNuevo] = useState(false);
  const [nuevo, setNuevo] = useState({ codigo: '', nombre: '', categoria: CATEGORIAS[0], marca: '', pvp: '0', stockMinimo: '0' });

  async function cargar() {
    const rows = await api.get<InventarioFila[]>('/inventario');
    setFilas(rows);
  }

  useEffect(() => {
    cargar();
  }, []);

  const visibles = useMemo(() => {
    const texto = q.toLowerCase();
    return filas.filter((f) => {
      const matchQ = !texto || f.codigo.toLowerCase().includes(texto) || f.producto.toLowerCase().includes(texto) || f.marca.toLowerCase().includes(texto);
      const matchFiltro = filtro === 'all' || f.estado === filtro;
      return matchQ && matchFiltro;
    });
  }, [filas, q, filtro]);

  function comenzarEdicion(fila: InventarioFila, campo: 'principal' | 'maleta' | 'min' | 'pvp') {
    setEditando({ productoId: fila.productoId, campo });
    setValorEdit(String(campo === 'min' ? fila.min : campo === 'pvp' ? fila.pvp : fila[campo]));
  }

  async function guardarEdicion(fila: InventarioFila) {
    if (!editando) return;
    const valor = Number(valorEdit);
    setEditando(null);
    if (Number.isNaN(valor)) return;

    try {
      if (editando.campo === 'principal' || editando.campo === 'maleta') {
        const bodega = editando.campo === 'principal' ? 'PRINCIPAL' : 'MALETA_MANTENIMIENTO';
        await api.patch(`/inventario/${fila.productoId}/ajuste`, { bodega, cantidad: valor });
        toast('Stock ajustado');
      } else if (editando.campo === 'min') {
        await api.patch(`/productos/${fila.productoId}`, { stockMinimo: Math.round(valor) });
        toast('Mínimo actualizado');
      } else {
        await api.patch(`/productos/${fila.productoId}`, { pvp: valor });
        toast('Precio actualizado');
      }
      cargar();
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'No se pudo guardar', true);
    }
  }

  function exportarCSV() {
    let csv = 'Codigo,Producto,Categoria,Marca,Principal,Maleta,Total,Minimo,PVP\n';
    filas.forEach((f) => {
      csv += `"${f.codigo}","${f.producto}","${f.categoria}","${f.marca}",${f.principal},${f.maleta},${f.total},${f.min},${f.pvp}\n`;
    });
    const blob = new Blob([csv], { type: 'text/csv' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = 'inventario.csv';
    a.click();
  }

  async function crearProducto() {
    if (!nuevo.codigo.trim() || !nuevo.nombre.trim()) return toast('Código y nombre obligatorios', true);
    try {
      await api.post('/productos', {
        codigo: nuevo.codigo.trim(),
        nombre: nuevo.nombre.trim(),
        categoria: nuevo.categoria,
        marca: nuevo.marca.trim() || 'NO DEFINIDO',
        pvp: Number(nuevo.pvp) || 0,
        stockMinimo: Number(nuevo.stockMinimo) || 0,
      });
      toast('Producto creado');
      setModalNuevo(false);
      setNuevo({ codigo: '', nombre: '', categoria: CATEGORIAS[0], marca: '', pvp: '0', stockMinimo: '0' });
      cargar();
    } catch (err) {
      toast(err instanceof ApiError ? err.message : 'No se pudo crear el producto', true);
    }
  }

  function EditableCell({ fila, campo, children }: { fila: InventarioFila; campo: 'principal' | 'maleta' | 'min' | 'pvp'; children: React.ReactNode }) {
    const activo = editando?.productoId === fila.productoId && editando.campo === campo;
    if (activo) {
      return (
        <td className="px-3 py-2 text-center">
          <input
            autoFocus
            type="number"
            step="0.01"
            value={valorEdit}
            onChange={(e) => setValorEdit(e.target.value)}
            onBlur={() => guardarEdicion(fila)}
            onKeyDown={(e) => e.key === 'Enter' && (e.target as HTMLInputElement).blur()}
            className="w-20 rounded border border-line px-1 py-0.5 text-center"
          />
        </td>
      );
    }
    return (
      <td className="cursor-pointer border-b border-dashed border-gold px-3 py-2 text-center font-semibold" onDoubleClick={() => comenzarEdicion(fila, campo)}>
        {children}
      </td>
    );
  }

  return (
    <section className="pt-6">
      <div className="rounded-2xl border border-line bg-card p-5.5">
        <h2 className="text-base font-semibold text-navy">Inventario completo</h2>
        <p className="mb-4 text-[13px] text-muted">Doble clic en celdas con borde punteado para editar stock, mínimo o precio.</p>

        <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Buscar por código, producto o marca..." className="input mb-3.5" />

        <div className="mb-3.5 flex flex-wrap gap-2">
          {FILTROS.map((f) => (
            <button
              key={f.key}
              onClick={() => setFiltro(f.key)}
              className={`cursor-pointer rounded-full border-[1.5px] px-3.5 py-1.5 text-[13px] font-semibold transition-colors duration-150 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-gold ${
                filtro === f.key ? 'border-navy bg-navy text-white' : 'border-line bg-white text-muted hover:border-navy hover:text-navy'
              }`}
            >
              {f.label}
            </button>
          ))}
        </div>

        <div className="mb-2.5 flex items-center gap-2.5">
          <span className="text-xs text-muted">
            {visibles.length} de {filas.length} productos
          </span>
          <Button small variant="ghost" className="ml-auto" onClick={exportarCSV}>
            Exportar inventario CSV
          </Button>
          <Button small variant="gold" onClick={() => setModalNuevo(true)}>
            + Producto nuevo
          </Button>
        </div>

        <div className="max-h-[560px] overflow-auto rounded-lg border border-line">
          <table className="w-full text-[13px]">
            <thead className="sticky top-0 bg-navy text-white">
              <tr>
                {['Código', 'Producto', 'Categoría', 'Princ.', 'Maleta', 'Total', 'Mín.', 'PVP', 'Estado'].map((h) => (
                  <th key={h} className="px-3 py-2.5 text-left text-[11px] uppercase tracking-wide">
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {visibles.length === 0 ? (
                <tr>
                  <td colSpan={9} className="p-10 text-center text-muted">
                    Sin resultados.
                  </td>
                </tr>
              ) : (
                visibles.map((f) => (
                  <tr key={f.productoId} className="border-b border-line hover:bg-[#FAFBF9]">
                    <td className="px-3 py-2">{f.codigo}</td>
                    <td className="px-3 py-2">{f.producto}</td>
                    <td className="px-3 py-2 text-xs text-muted">{f.categoria}</td>
                    <EditableCell fila={f} campo="principal">
                      {f.principal}
                    </EditableCell>
                    <EditableCell fila={f} campo="maleta">
                      {f.maleta}
                    </EditableCell>
                    <td className="px-3 py-2 text-center font-semibold">{f.total}</td>
                    <EditableCell fila={f} campo="min">
                      {f.min}
                    </EditableCell>
                    <EditableCell fila={f} campo="pvp">
                      {money(f.pvp)}
                    </EditableCell>
                    <td className="px-3 py-2">
                      <Pill tone={f.estado} />
                    </td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
      </div>

      <Modal open={modalNuevo} onClose={() => setModalNuevo(false)}>
        <h3 className="text-base font-semibold text-navy">Producto nuevo</h3>
        <p className="mb-4 text-sm text-muted">Completá los datos.</p>

        <label className="mb-1.5 block text-xs font-bold uppercase tracking-wide text-navy">Código</label>
        <input value={nuevo.codigo} onChange={(e) => setNuevo((n) => ({ ...n, codigo: e.target.value }))} className="input mb-3" />

        <label className="mb-1.5 block text-xs font-bold uppercase tracking-wide text-navy">Nombre</label>
        <input value={nuevo.nombre} onChange={(e) => setNuevo((n) => ({ ...n, nombre: e.target.value }))} className="input mb-3" />

        <div className="mb-3 grid grid-cols-2 gap-3">
          <div>
            <label className="mb-1.5 block text-xs font-bold uppercase tracking-wide text-navy">Categoría</label>
            <select value={nuevo.categoria} onChange={(e) => setNuevo((n) => ({ ...n, categoria: e.target.value }))} className="input">
              {CATEGORIAS.map((c) => (
                <option key={c} value={c}>
                  {c}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label className="mb-1.5 block text-xs font-bold uppercase tracking-wide text-navy">Marca</label>
            <input value={nuevo.marca} onChange={(e) => setNuevo((n) => ({ ...n, marca: e.target.value }))} placeholder="NO DEFINIDO" className="input" />
          </div>
        </div>

        <div className="mb-4 grid grid-cols-2 gap-3">
          <div>
            <label className="mb-1.5 block text-xs font-bold uppercase tracking-wide text-navy">PVP</label>
            <input type="number" min={0} step="0.01" value={nuevo.pvp} onChange={(e) => setNuevo((n) => ({ ...n, pvp: e.target.value }))} className="input" />
          </div>
          <div>
            <label className="mb-1.5 block text-xs font-bold uppercase tracking-wide text-navy">Stock mínimo</label>
            <input type="number" min={0} value={nuevo.stockMinimo} onChange={(e) => setNuevo((n) => ({ ...n, stockMinimo: e.target.value }))} className="input" />
          </div>
        </div>

        <div className="flex gap-2.5">
          <Button variant="ghost" onClick={() => setModalNuevo(false)}>
            Cancelar
          </Button>
          <Button variant="gold" className="ml-auto" onClick={crearProducto}>
            Crear
          </Button>
        </div>
      </Modal>
    </section>
  );
}

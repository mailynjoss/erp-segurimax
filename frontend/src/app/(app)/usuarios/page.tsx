'use client';

import { useEffect, useState, useCallback } from 'react';
import { api } from '@/lib/api';
import { Usuario } from '@/lib/types';
import { Button } from '@/components/ui/Button';
import { Modal } from '@/components/ui/Modal';
import { Skeleton } from '@/components/ui/Skeleton';

const ROL_LABEL: Record<string, string> = { ADMIN: 'Admin', BODEGUERO: 'Bodeguero', TECNICO: 'Técnico' };
const ROL_COLOR: Record<string, string> = {
  ADMIN: 'bg-[#1F3D2E] text-white',
  BODEGUERO: 'bg-blue-100 text-blue-700',
  TECNICO: 'bg-amber-100 text-amber-700',
};

type FormData = { nombre: string; email: string; password: string; rol: string };
const EMPTY: FormData = { nombre: '', email: '', password: '', rol: 'TECNICO' };

type PwdData = { passwordActual: string; passwordNueva: string; confirmar: string };
const EMPTY_PWD: PwdData = { passwordActual: '', passwordNueva: '', confirmar: '' };

export default function UsuariosPage() {
  const [usuarios, setUsuarios] = useState<Usuario[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  // Create / Edit modal
  const [modal, setModal] = useState<'crear' | 'editar' | null>(null);
  const [editTarget, setEditTarget] = useState<Usuario | null>(null);
  const [form, setForm] = useState<FormData>(EMPTY);
  const [formErr, setFormErr] = useState('');
  const [saving, setSaving] = useState(false);

  // Password modal
  const [pwdModal, setPwdModal] = useState<Usuario | null>(null);
  const [pwd, setPwd] = useState<PwdData>(EMPTY_PWD);
  const [pwdErr, setPwdErr] = useState('');
  const [savingPwd, setSavingPwd] = useState(false);

  // Delete confirm
  const [delTarget, setDelTarget] = useState<Usuario | null>(null);
  const [deleting, setDeleting] = useState(false);

  const cargar = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const lista = await api.get<Usuario[]>('/usuarios');
      setUsuarios(lista);
    } catch (e: unknown) {
      setError((e as Error).message || 'Error al cargar usuarios');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => { cargar(); }, [cargar]);

  function abrirCrear() {
    setForm(EMPTY);
    setFormErr('');
    setEditTarget(null);
    setModal('crear');
  }

  function abrirEditar(u: Usuario) {
    setForm({ nombre: u.nombre, email: u.email, password: '', rol: u.rol });
    setFormErr('');
    setEditTarget(u);
    setModal('editar');
  }

  async function guardar() {
    if (!form.nombre.trim() || !form.email.trim()) {
      setFormErr('Nombre y email son requeridos.');
      return;
    }
    if (modal === 'crear' && !form.password) {
      setFormErr('La contraseña es requerida al crear un usuario.');
      return;
    }
    setSaving(true);
    setFormErr('');
    try {
      if (modal === 'crear') {
        await api.post('/usuarios', { nombre: form.nombre, email: form.email, password: form.password, rol: form.rol });
      } else if (editTarget) {
        await api.patch(`/usuarios/${editTarget.id}`, { nombre: form.nombre, email: form.email, rol: form.rol });
      }
      setModal(null);
      cargar();
    } catch (e: unknown) {
      setFormErr((e as Error).message || 'Error al guardar');
    } finally {
      setSaving(false);
    }
  }

  async function cambiarPassword() {
    if (!pwd.passwordActual || !pwd.passwordNueva) { setPwdErr('Completá todos los campos.'); return; }
    if (pwd.passwordNueva !== pwd.confirmar) { setPwdErr('Las contraseñas nuevas no coinciden.'); return; }
    if (pwd.passwordNueva.length < 6) { setPwdErr('Mínimo 6 caracteres.'); return; }
    setSavingPwd(true);
    setPwdErr('');
    try {
      await api.patch(`/usuarios/${pwdModal!.id}/password`, {
        passwordActual: pwd.passwordActual,
        passwordNueva: pwd.passwordNueva,
      });
      setPwdModal(null);
      setPwd(EMPTY_PWD);
    } catch (e: unknown) {
      setPwdErr((e as Error).message || 'Error al cambiar contraseña');
    } finally {
      setSavingPwd(false);
    }
  }

  async function eliminar() {
    if (!delTarget) return;
    setDeleting(true);
    try {
      await api.delete(`/usuarios/${delTarget.id}`);
      setDelTarget(null);
      cargar();
    } catch (e: unknown) {
      alert((e as Error).message || 'Error al eliminar');
    } finally {
      setDeleting(false);
    }
  }

  return (
    <section className="pt-6">
      <div className="mb-5 flex items-center justify-between">
        <div>
          <h2 className="text-lg font-bold text-navy">Gestión de Usuarios</h2>
          <p className="text-[13px] text-muted">Administradores, bodegueros y técnicos del sistema.</p>
        </div>
        <Button onClick={abrirCrear}>+ Nuevo usuario</Button>
      </div>

      {error && (
        <div className="mb-4 rounded-xl border border-red-200 bg-red-50 p-3 text-[13px] text-red-700">{error}</div>
      )}

      <div className="overflow-hidden rounded-2xl border border-line bg-card">
        <table className="w-full text-[13px]">
          <thead className="bg-navy text-white">
            <tr>
              {['Nombre', 'Email', 'Rol', 'Alta', 'Acciones'].map((h) => (
                <th key={h} className="px-4 py-3 text-left text-[11px] uppercase tracking-wide">
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {loading ? (
              Array.from({ length: 5 }).map((_, i) => (
                <tr key={i} className="border-b border-line">
                  {Array.from({ length: 5 }).map((__, j) => (
                    <td key={j} className="px-4 py-3">
                      <Skeleton className="h-4 w-full" />
                    </td>
                  ))}
                </tr>
              ))
            ) : usuarios.length === 0 ? (
              <tr>
                <td colSpan={5} className="p-12 text-center text-muted">
                  No hay usuarios registrados.
                </td>
              </tr>
            ) : (
              usuarios.map((u) => (
                <tr key={u.id} className="border-b border-line last:border-0 transition-colors hover:bg-bg">
                  <td className="px-4 py-3 font-semibold">{u.nombre}</td>
                  <td className="px-4 py-3 text-muted">{u.email}</td>
                  <td className="px-4 py-3">
                    <span className={`rounded-full px-2.5 py-1 text-[11px] font-bold ${ROL_COLOR[u.rol] ?? 'bg-bg text-muted'}`}>
                      {ROL_LABEL[u.rol] ?? u.rol}
                    </span>
                  </td>
                  <td className="px-4 py-3 text-muted">
                    {new Date(u.createdAt).toLocaleDateString('es-EC', { day: '2-digit', month: '2-digit', year: 'numeric' })}
                  </td>
                  <td className="px-4 py-3">
                    <div className="flex gap-1.5">
                      <Button variant="ghost" small onClick={() => abrirEditar(u)}>
                        Editar
                      </Button>
                      <Button
                        variant="blue"
                        small
                        onClick={() => { setPwdModal(u); setPwd(EMPTY_PWD); setPwdErr(''); }}
                      >
                        Contraseña
                      </Button>
                      <Button variant="ghost" small onClick={() => setDelTarget(u)}>
                        <span className="text-red-600">Eliminar</span>
                      </Button>
                    </div>
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      </div>

      {/* Modal crear/editar */}
      <Modal open={modal !== null} onClose={() => setModal(null)}>
        <h3 className="mb-5 text-base font-bold text-navy">
          {modal === 'crear' ? 'Nuevo usuario' : `Editar · ${editTarget?.nombre}`}
        </h3>
        <div className="flex flex-col gap-3.5">
          <div>
            <label className="mb-1 block text-[11px] font-semibold uppercase tracking-widest text-muted">Nombre</label>
            <input
              className="input w-full"
              value={form.nombre}
              onChange={(e) => setForm((f) => ({ ...f, nombre: e.target.value }))}
              placeholder="Nombre completo"
            />
          </div>
          <div>
            <label className="mb-1 block text-[11px] font-semibold uppercase tracking-widest text-muted">Email</label>
            <input
              type="email"
              className="input w-full"
              value={form.email}
              onChange={(e) => setForm((f) => ({ ...f, email: e.target.value }))}
              placeholder="correo@serlogin.com"
            />
          </div>
          {modal === 'crear' && (
            <div>
              <label className="mb-1 block text-[11px] font-semibold uppercase tracking-widest text-muted">
                Contraseña inicial
              </label>
              <input
                type="password"
                className="input w-full"
                value={form.password}
                onChange={(e) => setForm((f) => ({ ...f, password: e.target.value }))}
                placeholder="Mínimo 6 caracteres"
              />
            </div>
          )}
          <div>
            <label className="mb-1 block text-[11px] font-semibold uppercase tracking-widest text-muted">Rol</label>
            <select
              className="input w-full"
              value={form.rol}
              onChange={(e) => setForm((f) => ({ ...f, rol: e.target.value }))}
            >
              <option value="ADMIN">Administrador</option>
              <option value="BODEGUERO">Bodeguero</option>
              <option value="TECNICO">Técnico</option>
            </select>
          </div>
          {formErr && <p className="rounded-lg bg-red-50 border border-red-200 p-2.5 text-[13px] text-red-700">{formErr}</p>}
          <div className="flex justify-end gap-2 pt-1">
            <Button variant="ghost" onClick={() => setModal(null)} disabled={saving}>
              Cancelar
            </Button>
            <Button variant="gold" onClick={guardar} disabled={saving}>
              {saving ? 'Guardando…' : modal === 'crear' ? 'Crear usuario' : 'Guardar cambios'}
            </Button>
          </div>
        </div>
      </Modal>

      {/* Modal cambio de contraseña */}
      <Modal open={pwdModal !== null} onClose={() => setPwdModal(null)}>
        <h3 className="mb-5 text-base font-bold text-navy">
          Cambiar contraseña · {pwdModal?.nombre}
        </h3>
        <div className="flex flex-col gap-3.5">
          <div>
            <label className="mb-1 block text-[11px] font-semibold uppercase tracking-widest text-muted">
              Contraseña actual
            </label>
            <input
              type="password"
              className="input w-full"
              value={pwd.passwordActual}
              onChange={(e) => setPwd((p) => ({ ...p, passwordActual: e.target.value }))}
            />
          </div>
          <div>
            <label className="mb-1 block text-[11px] font-semibold uppercase tracking-widest text-muted">
              Nueva contraseña
            </label>
            <input
              type="password"
              className="input w-full"
              value={pwd.passwordNueva}
              onChange={(e) => setPwd((p) => ({ ...p, passwordNueva: e.target.value }))}
            />
          </div>
          <div>
            <label className="mb-1 block text-[11px] font-semibold uppercase tracking-widest text-muted">
              Confirmar nueva contraseña
            </label>
            <input
              type="password"
              className="input w-full"
              value={pwd.confirmar}
              onChange={(e) => setPwd((p) => ({ ...p, confirmar: e.target.value }))}
            />
          </div>
          {pwdErr && <p className="rounded-lg bg-red-50 border border-red-200 p-2.5 text-[13px] text-red-700">{pwdErr}</p>}
          <div className="flex justify-end gap-2 pt-1">
            <Button variant="ghost" onClick={() => setPwdModal(null)} disabled={savingPwd}>
              Cancelar
            </Button>
            <Button variant="navy" onClick={cambiarPassword} disabled={savingPwd}>
              {savingPwd ? 'Cambiando…' : 'Cambiar contraseña'}
            </Button>
          </div>
        </div>
      </Modal>

      {/* Confirm eliminar */}
      <Modal open={delTarget !== null} onClose={() => setDelTarget(null)}>
        <div className="text-center">
          <div className="mx-auto mb-4 flex h-14 w-14 items-center justify-center rounded-full bg-red-100 text-2xl text-red-600">
            ⚠
          </div>
          <h3 className="mb-2 text-base font-bold text-navy">Eliminar usuario</h3>
          <p className="mb-6 text-[13px] text-muted">
            ¿Confirmás eliminar a <strong>{delTarget?.nombre}</strong>? Esta acción no se puede deshacer.
          </p>
          <div className="flex justify-center gap-3">
            <Button variant="ghost" onClick={() => setDelTarget(null)} disabled={deleting}>
              Cancelar
            </Button>
            <Button
              variant="navy"
              className="bg-red-600 hover:bg-red-700"
              onClick={eliminar}
              disabled={deleting}
            >
              {deleting ? 'Eliminando…' : 'Sí, eliminar'}
            </Button>
          </div>
        </div>
      </Modal>
    </section>
  );
}

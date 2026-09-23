'use client';

import { useState, FormEvent } from 'react';
import { useAuth } from '@/context/AuthContext';
import { ApiError } from '@/lib/api';

export default function LoginPage() {
  const { login } = useAuth();
  const [email, setEmail] = useState('admin@serlogin.com');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  async function handleSubmit(e: FormEvent) {
    e.preventDefault();
    setError('');
    setLoading(true);
    try {
      await login(email, password);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'No se pudo iniciar sesión');
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="flex flex-1 items-center justify-center bg-bg px-4">
      <div className="w-full max-w-sm">
        <div className="mb-8 text-center">
          <h1 className="text-xl font-bold text-navy tracking-wide">Control de Inventario</h1>
          <p className="mt-1 text-xs font-semibold uppercase tracking-[2px] text-gold">
            Serlogin · Egresos · Ingresos
          </p>
        </div>

        <form onSubmit={handleSubmit} className="rounded-2xl border border-line bg-card p-7 shadow-sm">
          <h2 className="mb-1 text-base font-semibold text-navy">Iniciar sesión</h2>
          <p className="mb-5 text-sm text-muted">Ingresá con tu cuenta de Serlogin.</p>

          <label htmlFor="email" className="mb-1.5 block text-xs font-bold uppercase tracking-wide text-navy">
            Email
          </label>
          <input
            id="email"
            type="email"
            required
            autoComplete="email"
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            className="input mb-4"
          />

          <label htmlFor="password" className="mb-1.5 block text-xs font-bold uppercase tracking-wide text-navy">
            Contraseña
          </label>
          <input
            id="password"
            type="password"
            required
            autoComplete="current-password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            className="input mb-4"
          />

          {error && (
            <div role="alert" className="mb-4 rounded-lg border border-[#F2BDB6] bg-red-bg px-3 py-2 text-sm text-red">
              {error}
            </div>
          )}

          <button
            type="submit"
            disabled={loading}
            className="flex w-full cursor-pointer items-center justify-center gap-2 rounded-lg bg-navy py-2.5 text-sm font-bold text-white transition-all duration-200 active:scale-[0.98] hover:bg-navy-d focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-gold disabled:cursor-not-allowed disabled:opacity-50 disabled:active:scale-100"
          >
            {loading && <span className="h-3.5 w-3.5 animate-spin rounded-full border-2 border-white/40 border-t-white" aria-hidden="true" />}
            {loading ? 'Ingresando…' : 'Ingresar'}
          </button>
        </form>
      </div>
    </div>
  );
}

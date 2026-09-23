'use client';

import { useEffect } from 'react';
import Link from 'next/link';
import { usePathname, useRouter } from 'next/navigation';
import { useAuth } from '@/context/AuthContext';

const NAV_ITEMS = [
  { href: '/dashboard', label: 'Tablero' },
  { href: '/compras', label: 'Compras' },
  { href: '/ordenes', label: 'Orden de Trabajo' },
  { href: '/ordenes/historial', label: 'Historial Órdenes' },
  { href: '/traslados', label: 'Traslado' },
  { href: '/inventario', label: 'Inventario' },
  { href: '/kardex', label: 'Movimientos (Kardex)' },
  { href: '/usuarios', label: 'Usuarios' },
];

export default function AppLayout({ children }: { children: React.ReactNode }) {
  const { usuario, loading, logout } = useAuth();
  const pathname = usePathname();
  const router = useRouter();

  useEffect(() => {
    if (!loading && !usuario) {
      router.replace('/login');
    }
  }, [loading, usuario, router]);

  if (loading || !usuario) {
    return (
      <div className="flex flex-1 items-center justify-center gap-2.5 text-muted">
        <span className="h-4 w-4 animate-spin rounded-full border-2 border-line border-t-navy" aria-hidden="true" />
        Cargando…
      </div>
    );
  }

  return (
    <>
      <header className="border-b-4 border-gold bg-gradient-to-br from-navy to-navy-d text-white">
        <div className="mx-auto max-w-[1280px] px-4 pt-5">
          <div className="flex flex-wrap items-baseline gap-3">
            <h1 className="text-lg font-bold tracking-wide">Control de Inventario</h1>
            <span className="text-xs font-semibold uppercase tracking-[2px] text-gold">
              Serlogin · Egresos · Ingresos
            </span>
            <div className="ml-auto flex items-center gap-3 text-sm">
              <span className="text-[#cdd6cf]">{usuario.nombre}</span>
              <button
                onClick={logout}
                className="cursor-pointer rounded-md border border-white/20 px-3 py-1 text-xs font-semibold transition-colors duration-150 hover:bg-white/10 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-gold"
              >
                Salir
              </button>
            </div>
          </div>
          <nav className="mt-4 flex flex-wrap gap-1">
            {NAV_ITEMS.map((item) => {
              const active = pathname === item.href;
              return (
                <Link
                  key={item.href}
                  href={item.href}
                  className={`rounded-t-lg px-4 py-2.5 text-sm font-semibold transition-colors duration-150 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-gold ${
                    active ? 'bg-bg text-navy' : 'text-[#cdd6cf] hover:bg-white/10 hover:text-white'
                  }`}
                >
                  {item.label}
                </Link>
              );
            })}
          </nav>
        </div>
      </header>
      <main className="mx-auto w-full max-w-[1280px] flex-1 px-4 pb-16">{children}</main>
    </>
  );
}

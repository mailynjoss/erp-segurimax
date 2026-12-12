'use client';

import { createContext, useContext, useRef, useState, ReactNode } from 'react';

interface ToastState {
  message: string;
  error: boolean;
  visible: boolean;
}

interface ToastContextValue {
  toast: (message: string, error?: boolean) => void;
}

const ToastContext = createContext<ToastContextValue | undefined>(undefined);

export function ToastProvider({ children }: { children: ReactNode }) {
  const [state, setState] = useState<ToastState>({ message: '', error: false, visible: false });
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  function toast(message: string, error = false) {
    if (timer.current) clearTimeout(timer.current);
    setState({ message, error, visible: true });
    timer.current = setTimeout(() => setState((s) => ({ ...s, visible: false })), 2600);
  }

  return (
    <ToastContext.Provider value={{ toast }}>
      {children}
      <div
        className={`fixed bottom-6 left-1/2 z-[99] -translate-x-1/2 rounded-xl border-l-4 px-6 py-3.5 text-sm font-semibold text-white shadow-2xl transition-transform duration-300 ${
          state.visible ? 'translate-y-0' : 'translate-y-[120px]'
        } ${state.error ? 'border-red bg-navy' : 'border-gold bg-navy'}`}
      >
        {state.message}
      </div>
    </ToastContext.Provider>
  );
}

export function useToast() {
  const ctx = useContext(ToastContext);
  if (!ctx) throw new Error('useToast debe usarse dentro de ToastProvider');
  return ctx;
}

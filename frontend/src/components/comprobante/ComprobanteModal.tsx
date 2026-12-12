'use client';

import { useState } from 'react';
import { Modal } from '@/components/ui/Modal';
import { Button } from '@/components/ui/Button';
import { ComprobanteImprimible, Comprobante } from './ComprobanteImprimible';

export function ComprobanteModal({ docs, onClose }: { docs: Comprobante[] | null; onClose: () => void }) {
  const [idx, setIdx] = useState(0);

  if (!docs) return null;
  const multi = docs.length > 1;

  return (
    <Modal open onClose={onClose} wide>
      <div id="print-area">
        <ComprobanteImprimible doc={docs[idx]} />
      </div>
      <div className="no-print mt-4 flex flex-wrap items-center gap-2.5">
        <Button variant="ghost" onClick={onClose}>
          Cerrar
        </Button>
        {multi && (
          <Button variant="navy" disabled={idx === 0} onClick={() => setIdx((i) => i - 1)}>
            ◀ Anterior
          </Button>
        )}
        <Button variant="gold" className="ml-auto" onClick={() => window.print()}>
          Imprimir / PDF
        </Button>
        {multi && (
          <Button variant="blue" disabled={idx === docs.length - 1} onClick={() => setIdx((i) => i + 1)}>
            Siguiente ({idx + 1}/{docs.length}) ▶
          </Button>
        )}
      </div>
    </Modal>
  );
}

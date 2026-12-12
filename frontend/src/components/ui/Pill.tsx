type PillTone = 'ok' | 'neg' | 'vac' | 'low' | 'buy';

const STYLES: Record<PillTone, string> = {
  ok: 'bg-green-bg text-green',
  neg: 'bg-red-bg text-red',
  vac: 'bg-amber-bg text-amber',
  low: 'bg-amber-bg text-amber',
  buy: 'bg-blue-bg text-blue',
};

const LABEL: Record<PillTone, string> = {
  ok: 'OK',
  neg: 'NEGATIVO',
  vac: 'MALETA VACÍA',
  low: 'BAJO MÍN.',
  buy: 'NUEVO',
};

export function Pill({ tone, children }: { tone: PillTone; children?: React.ReactNode }) {
  return (
    <span className={`inline-block whitespace-nowrap rounded-full px-2.5 py-0.5 text-[11px] font-extrabold tracking-wide ${STYLES[tone]}`}>
      {children ?? LABEL[tone]}
    </span>
  );
}

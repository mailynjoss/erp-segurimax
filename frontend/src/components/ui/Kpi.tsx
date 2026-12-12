type Tone = 'default' | 'danger' | 'warn' | 'blue';

const ACCENT: Record<Tone, string> = {
  default: 'before:bg-gold',
  danger: 'before:bg-red',
  warn: 'before:bg-amber',
  blue: 'before:bg-blue',
};

const VALUE_COLOR: Record<Tone, string> = {
  default: 'text-navy',
  danger: 'text-red',
  warn: 'text-amber',
  blue: 'text-blue',
};

export function Kpi({ label, value, tone = 'default' }: { label: string; value: string | number; tone?: Tone }) {
  return (
    <div
      className={`relative overflow-hidden rounded-2xl border border-line bg-card p-4 before:absolute before:inset-y-0 before:left-0 before:w-1 ${ACCENT[tone]}`}
    >
      <div className="text-[11px] font-bold uppercase tracking-wide text-muted">{label}</div>
      <div className={`mt-1.5 text-2xl font-extrabold ${VALUE_COLOR[tone]}`}>{value}</div>
    </div>
  );
}

type StockBoxTone = 'ok' | 'no' | 'info';

const STYLES: Record<StockBoxTone, string> = {
  ok: 'bg-green-bg border-[#ADE0C2] text-green',
  no: 'bg-red-bg border-[#F2BDB6] text-red',
  info: 'bg-blue-bg border-[#B8D6E8] text-blue',
};

export function StockBox({ tone, children, className = '' }: { tone: StockBoxTone; children: React.ReactNode; className?: string }) {
  return <div className={`mt-3.5 rounded-lg border px-4 py-3.5 text-sm ${STYLES[tone]} ${className}`}>{children}</div>;
}

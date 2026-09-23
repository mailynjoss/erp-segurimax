export function money(n: number): string {
  return '$' + (n || 0).toLocaleString('es-EC', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
}

export function today(): string {
  return new Date().toISOString().slice(0, 10);
}

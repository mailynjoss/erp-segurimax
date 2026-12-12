import { money } from '@/lib/format';

export interface ComprobanteLinea {
  codigo: string;
  producto: string;
  cant: number;
  val: number;
}

export interface Comprobante {
  tipo: string;
  doc: string;
  bodega: string;
  usuario?: string;
  placa?: string;
  fecha: string;
  obs?: string;
  lines: ComprobanteLinea[];
}

const IVA = 0.15;

export function ComprobanteImprimible({ doc }: { doc: Comprobante }) {
  const subtotal = doc.lines.reduce((acc, l) => acc + l.cant * l.val, 0);
  const iva = subtotal * IVA;
  const total = subtotal + iva;

  return (
    <div className="text-[#1a1a1a]">
      <div className="relative flex h-[54px] items-center bg-navy px-5 [&::after]:absolute [&::after]:inset-y-0 [&::after]:right-0 [&::after]:-z-0 [&::after]:w-[42%] [&::after]:bg-gold border-b-[5px] border-gold overflow-hidden">
        <div className="z-10 font-extrabold tracking-wide text-white">
          SERLOGIN S.A.S.
          <small className="block text-[8px] tracking-[3px] text-gold font-semibold">SERVICIO DE MOVILIZACIÓN</small>
        </div>
      </div>
      <div className="p-5">
        <div className="mb-4 text-right text-[15px] font-extrabold text-navy">
          Portoviejo, {doc.fecha}
          <br />
          {doc.tipo} – {doc.doc}
        </div>
        <div className="mb-3.5 text-[13px] leading-7">
          <b className="text-navy">Usuario:</b> {doc.usuario || '—'}
          {doc.placa ? (
            <>
              {' '}
              &nbsp; <b className="text-navy">Placa:</b> {doc.placa}
            </>
          ) : null}
          <br />
          <b className="text-navy">Bodega:</b> {doc.bodega}
        </div>
        <table className="w-full border-collapse text-xs">
          <thead>
            <tr>
              {['COD', 'CANT', 'DESCRIPCIÓN', 'P.UNIT', 'P.TOTAL'].map((h) => (
                <th key={h} className="bg-navy px-2.5 py-1.5 text-left text-white">
                  {h}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {doc.lines.map((l, i) => (
              <tr key={i}>
                <td className="border border-[#ccc] px-2.5 py-1.5">{l.codigo}</td>
                <td className="border border-[#ccc] px-2.5 py-1.5 text-center">{l.cant.toFixed(2)}</td>
                <td className="border border-[#ccc] px-2.5 py-1.5">{l.producto}</td>
                <td className="border border-[#ccc] px-2.5 py-1.5 text-center">{l.val.toFixed(2)}</td>
                <td className="border border-[#ccc] px-2.5 py-1.5 text-center">{(l.cant * l.val).toFixed(2)}</td>
              </tr>
            ))}
          </tbody>
        </table>
        <div className="mt-3.5 text-right text-[13px] font-extrabold leading-8 text-navy">
          SUBTOTAL: {money(subtotal)}
          <br />
          IVA 15%: {money(iva)}
          <br />
          VALOR TOTAL: {money(total)}
        </div>
        <div className="mt-3.5 text-[13px]">
          <b className="text-navy">Observación:</b> {doc.obs || '—'}
        </div>
        <div className="mt-6 flex flex-wrap justify-between gap-1.5 border-t-2 border-gold pt-2.5 text-[11px] text-muted">
          <span>Portoviejo · Manabí · Ecuador</span>
          <span>serlogin@prosegurimax.com</span>
          <span>096 225 3277</span>
        </div>
      </div>
    </div>
  );
}

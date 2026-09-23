const prisma = require('../../config/prisma');
const { COD_BODEGA, IVA } = require('../../shared/constants');
const { NotFoundError } = require('../../shared/errors');

const TIPO_LABEL = {
  FACTURA_COMPRA: 'Factura De Compra',
  EGRESO_BODEGA: 'Egreso De Bodega',
  INGRESO_BODEGA: 'Ingreso De Bodega',
  ORDEN_TRABAJO: 'Orden de Trabajo',
  AJUSTE: 'Ajuste',
};

const BODEGA_LABEL = {
  PRINCIPAL: 'PRINCIPAL',
  MALETA_MANTENIMIENTO: 'MALETA MANTENIMIENTO',
};

function mapKardexRow(k) {
  return {
    id: k.id,
    empresa: k.empresa,
    fecha: k.fecha.toISOString().slice(0, 10),
    tipo: TIPO_LABEL[k.tipo],
    signo: k.signo === 'POSITIVO' ? '+' : '-',
    documento: k.documento,
    codigoBodega: COD_BODEGA[k.bodega],
    bodega: BODEGA_LABEL[k.bodega],
    cantidad: Number(k.cantidad),
    valor: Number(k.valor),
    observacion: k.observacion,
    producto: k.producto.nombre,
    codigo: k.producto.codigo,
    acumulado: Number(k.acumulado),
  };
}

async function listarKardex({ tipo, q, page = 1, pageSize = 50 }) {
  const where = {
    ...(tipo && tipo !== 'all' ? { tipo } : {}),
    ...(q
      ? {
          OR: [
            { producto: { nombre: { contains: q, mode: 'insensitive' } } },
            { documento: { contains: q, mode: 'insensitive' } },
            { observacion: { contains: q, mode: 'insensitive' } },
          ],
        }
      : {}),
  };

  const [items, total] = await Promise.all([
    prisma.kardex.findMany({
      where,
      include: { producto: true },
      orderBy: { id: 'desc' },
      skip: (page - 1) * pageSize,
      take: pageSize,
    }),
    prisma.kardex.count({ where }),
  ]);

  return { items: items.map(mapKardexRow), total };
}

async function exportarCSV() {
  const filas = await prisma.kardex.findMany({ include: { producto: true }, orderBy: { id: 'asc' } });
  let csv = 'EMPRESA,FECHA EMISION,TIPO MOVIMIENTO,SIGNO,DOCUMENTO,CODIGO BODEGA,BODEGA,CANTIDAD,VALOR,OBSERVACION,PRODUCTO,ACUMULADO\n';
  for (const k of filas) {
    const row = mapKardexRow(k);
    csv += `"${row.empresa}",${row.fecha},"${row.tipo}",${row.signo},${row.documento},${row.codigoBodega},"${row.bodega}",${row.cantidad.toFixed(4)},${row.valor.toFixed(6)},"${row.observacion}","${row.producto}",${row.acumulado.toFixed(4)}\n`;
  }
  return csv;
}

async function obtenerComprobante(id) {
  const k = await prisma.kardex.findUnique({ where: { id }, include: { producto: true } });
  if (!k) throw new NotFoundError('Movimiento no encontrado');

  const row = mapKardexRow(k);
  const subtotal = row.cantidad * row.valor;
  const iva = subtotal * IVA;

  return {
    tipo: row.tipo.toUpperCase(),
    doc: row.documento,
    bodega: row.bodega,
    usuario: '',
    fecha: row.fecha,
    obs: row.observacion,
    lines: [{ codigo: row.codigo, producto: row.producto, cant: row.cantidad, val: row.valor }],
    subtotal,
    iva,
    total: subtotal + iva,
  };
}

module.exports = { listarKardex, exportarCSV, obtenerComprobante, mapKardexRow };

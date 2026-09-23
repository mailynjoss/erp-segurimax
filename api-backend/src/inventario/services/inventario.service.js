const prisma = require('../../config/prisma');
const { estadoDe } = require('./dashboard.service');

async function listarInventario({ q, filtro }) {
  const productos = await prisma.producto.findMany({
    where: q
      ? {
          OR: [
            { codigo: { contains: q, mode: 'insensitive' } },
            { nombre: { contains: q, mode: 'insensitive' } },
            { marca: { contains: q, mode: 'insensitive' } },
          ],
        }
      : undefined,
    include: { stocks: true },
    orderBy: { nombre: 'asc' },
  });

  let filas = productos.map((p) => {
    const principal = p.stocks.find((s) => s.bodega === 'PRINCIPAL')?.cantidad || 0;
    const maleta = p.stocks.find((s) => s.bodega === 'MALETA_MANTENIMIENTO')?.cantidad || 0;
    const total = principal + maleta;
    return {
      productoId: p.id,
      codigo: p.codigo,
      producto: p.nombre,
      categoria: p.categoria,
      marca: p.marca,
      principal,
      maleta,
      total,
      min: p.stockMinimo,
      pvp: Number(p.pvp),
      estado: estadoDe(principal, maleta, p.stockMinimo, total),
    };
  });

  if (filtro && filtro !== 'all') {
    filas = filas.filter((f) => f.estado === filtro);
  }

  return filas;
}

module.exports = { listarInventario };

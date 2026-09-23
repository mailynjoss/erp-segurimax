const prisma = require('../../config/prisma');

function estadoDe(principal, maleta, min, total) {
  if (maleta < 0) return 'neg';
  if (min > 0 && total < min) return 'low';
  if (maleta === 0) return 'vac';
  return 'ok';
}

async function obtenerDashboard() {
  const productos = await prisma.producto.findMany({ include: { stocks: true } });

  let stockTotal = 0;
  let valorInventario = 0;
  let bajoMinimo = 0;
  let maletasNegativas = 0;
  let maletasVacias = 0;
  const reposicion = [];
  const atencion = [];

  for (const p of productos) {
    const principal = p.stocks.find((s) => s.bodega === 'PRINCIPAL')?.cantidad || 0;
    const maleta = p.stocks.find((s) => s.bodega === 'MALETA_MANTENIMIENTO')?.cantidad || 0;
    const total = principal + maleta;
    stockTotal += total;
    valorInventario += total * Number(p.pvp);

    if (maleta < 0) maletasNegativas++;
    else if (maleta === 0) maletasVacias++;
    if (p.stockMinimo > 0 && total < p.stockMinimo) {
      bajoMinimo++;
      reposicion.push({ productoId: p.id, codigo: p.codigo, producto: p.nombre, total, min: p.stockMinimo, faltan: p.stockMinimo - total });
    }
    if (maleta < 0 || (maleta === 0 && principal > 0)) {
      atencion.push({ productoId: p.id, codigo: p.codigo, producto: p.nombre, principal, maleta, estado: maleta < 0 ? 'NEGATIVO' : 'VACIA' });
    }
  }

  return {
    kpis: {
      productos: productos.length,
      stockTotal,
      valorInventario: Number(valorInventario.toFixed(2)),
      bajoMinimo,
      maletasNegativas,
      maletasVacias,
    },
    reposicion,
    atencion,
  };
}

module.exports = { obtenerDashboard, estadoDe };

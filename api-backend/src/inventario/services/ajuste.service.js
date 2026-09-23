const prisma = require('../../config/prisma');
const repo = require('../repository');
const { NotFoundError, AppError } = require('../../shared/errors');

async function ajustarStock({ productoId, bodega, cantidad }, usuarioId) {
  if (cantidad < 0) throw new AppError('La cantidad no puede ser negativa');

  return prisma.$transaction(async (tx) => {
    const producto = await tx.producto.findUnique({ where: { id: productoId } });
    if (!producto) throw new NotFoundError('Producto no encontrado');

    const actual = await repo.lockStockCantidad(tx, productoId, bodega);
    const delta = cantidad - actual;

    if (delta !== 0) {
      await repo.ajustarStock(tx, productoId, bodega, delta);
      await repo.insertKardex(tx, {
        tipo: 'AJUSTE',
        signo: delta >= 0 ? 'POSITIVO' : 'NEGATIVO',
        documento: 'AJUSTE',
        bodega,
        cantidad: Math.abs(delta),
        valor: Number(producto.pvp),
        observacion: `Ajuste manual: ${actual} → ${cantidad}`,
        productoId,
        usuarioId,
        fecha: new Date().toISOString().slice(0, 10),
      });
    }

    return { productoId, bodega, cantidad };
  });
}

module.exports = { ajustarStock };

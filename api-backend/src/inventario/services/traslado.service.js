const prisma = require('../../config/prisma');
const repo = require('../repository');
const eventBus = require('../../shared/eventBus');
const { NotFoundError, StockInsuficienteError } = require('../../shared/errors');

async function registrarTraslado({ productoId, cantidad, responsable, observacion, fecha }, usuarioId) {
  const hoy = fecha || new Date().toISOString().slice(0, 10);

  const resultado = await prisma.$transaction(async (tx) => {
    const producto = await tx.producto.findUnique({ where: { id: productoId } });
    if (!producto) throw new NotFoundError('Producto no encontrado');

    const principalActual = await repo.lockStockCantidad(tx, productoId, 'PRINCIPAL');
    if (cantidad > principalActual) {
      throw new StockInsuficienteError('Stock insuficiente en Principal', { disponible: principalActual, pedido: cantidad });
    }
    await repo.lockStockCantidad(tx, productoId, 'MALETA_MANTENIMIENTO');

    const documentoEgreso = await repo.nextDocumento(tx);
    const documentoIngreso = await repo.nextDocumento(tx);

    await repo.ajustarStock(tx, productoId, 'PRINCIPAL', -cantidad);
    await repo.ajustarStock(tx, productoId, 'MALETA_MANTENIMIENTO', cantidad);

    await repo.insertKardex(tx, {
      tipo: 'EGRESO_BODEGA',
      signo: 'NEGATIVO',
      documento: documentoEgreso,
      bodega: 'PRINCIPAL',
      cantidad,
      valor: Number(producto.pvp),
      observacion,
      productoId,
      usuarioId,
      fecha: hoy,
    });

    await repo.insertKardex(tx, {
      tipo: 'INGRESO_BODEGA',
      signo: 'POSITIVO',
      documento: documentoIngreso,
      bodega: 'MALETA_MANTENIMIENTO',
      cantidad,
      valor: Number(producto.pvp),
      observacion,
      productoId,
      usuarioId,
      fecha: hoy,
    });

    await tx.traslado.create({
      data: {
        productoId,
        cantidad,
        responsable: responsable || '',
        observacion: observacion || '',
        documentoEgreso,
        documentoIngreso,
        fecha: new Date(hoy),
        usuarioId,
      },
    });

    return { producto, documentoEgreso, documentoIngreso };
  });

  eventBus.emit('kardex.nuevo_movimiento', { tipo: 'TRASLADO', documentoEgreso: resultado.documentoEgreso, documentoIngreso: resultado.documentoIngreso });

  const { producto, documentoEgreso, documentoIngreso } = resultado;
  return {
    documentoEgreso,
    documentoIngreso,
    comprobantes: [
      { tipo: 'EGRESO DE BODEGA', doc: documentoEgreso, bodega: 'PRINCIPAL', usuario: responsable || '', fecha: hoy, obs: observacion || '', lines: [{ codigo: producto.codigo, producto: producto.nombre, cant: cantidad, val: Number(producto.pvp) }] },
      { tipo: 'INGRESO DE BODEGA', doc: documentoIngreso, bodega: 'MALETA MANTENIMIENTO', usuario: responsable || '', fecha: hoy, obs: observacion || '', lines: [{ codigo: producto.codigo, producto: producto.nombre, cant: cantidad, val: Number(producto.pvp) }] },
    ],
  };
}

module.exports = { registrarTraslado };

const prisma = require('../../config/prisma');
const repo = require('../repository');
const eventBus = require('../../shared/eventBus');
const { AppError } = require('../../shared/errors');

async function registrarCompra({ factura, proveedor, fecha, observacion, lineas }, usuarioId) {
  if (!lineas || !lineas.length) {
    throw new AppError('La compra necesita al menos una línea');
  }

  const resultado = await prisma.$transaction(async (tx) => {
    const numeroFactura = factura || (await repo.nextDocumento(tx));
    const lineasResueltas = [];

    for (const linea of lineas) {
      let producto = await repo.findProductoByCodigo(tx, linea.codigo);

      if (!producto) {
        if (!linea.nombreSiNuevo) {
          throw new AppError(`El código "${linea.codigo}" no existe y no se indicó nombre para crearlo`);
        }
        producto = await repo.createProducto(tx, {
          codigo: linea.codigo,
          nombre: linea.nombreSiNuevo,
          categoria: linea.categoriaSiNuevo || 'NO DEFINIDO',
          marca: linea.marcaSiNuevo || 'NO DEFINIDO',
          pvp: linea.pvpSiNuevo || 0,
          stockMinimo: 0,
        });
      }

      const valorUnitario = linea.costoUnitario || Number(producto.pvp);

      await repo.ajustarStock(tx, producto.id, 'PRINCIPAL', linea.cantidad);
      await repo.insertKardex(tx, {
        tipo: 'FACTURA_COMPRA',
        signo: 'POSITIVO',
        documento: numeroFactura,
        bodega: 'PRINCIPAL',
        cantidad: linea.cantidad,
        valor: valorUnitario,
        observacion: observacion || proveedor,
        productoId: producto.id,
        usuarioId,
        fecha,
      });

      lineasResueltas.push({ productoId: producto.id, cantidad: linea.cantidad, costoUnitario: valorUnitario, codigo: producto.codigo, nombre: producto.nombre });
    }

    const compra = await tx.compra.create({
      data: {
        factura: numeroFactura,
        proveedor: proveedor || '',
        fecha: new Date(fecha),
        observacion: observacion || '',
        usuarioId,
        detalles: {
          create: lineasResueltas.map((l) => ({
            productoId: l.productoId,
            cantidad: l.cantidad,
            costoUnitario: l.costoUnitario,
          })),
        },
      },
    });

    return { compra, lineasResueltas, numeroFactura };
  });

  eventBus.emit('kardex.nuevo_movimiento', { tipo: 'FACTURA_COMPRA', documento: resultado.numeroFactura });

  return {
    factura: resultado.numeroFactura,
    comprobante: {
      tipo: 'FACTURA DE COMPRA / INGRESO',
      doc: resultado.numeroFactura,
      bodega: 'PRINCIPAL',
      usuario: proveedor || '',
      fecha,
      obs: observacion || proveedor || '',
      lines: resultado.lineasResueltas.map((l) => ({ codigo: l.codigo, producto: l.nombre, cant: l.cantidad, val: l.costoUnitario })),
    },
  };
}

module.exports = { registrarCompra };

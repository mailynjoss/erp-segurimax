const prisma = require('../../config/prisma');
const repo = require('../repository');
const eventBus = require('../../shared/eventBus');
const { AppError, NotFoundError, StockInsuficienteError } = require('../../shared/errors');

async function registrarOrden({
  numero, placa, tecnico, observacion, fecha, km, lineas,
  // Servicios fijos
  svFiltroAire, svLubricCadena, svFrenoDelantero, svFrenoTrasero, svEngraseGeneral,
  // Mediciones
  medMmDelantera, medMmTrasera, medBateria, medCompresion, medBujia,
  // Servicios variables
  svCambioAceite, svTipoAceite, svCambioTubo, svLlantaDelantera, svLlantaTrasera, svKitArrastre,
  // Evidencia
  fotoOdometroUrl, fotoAdicionalUrl, llantaPendienteConductor,
}, usuarioId) {
  const hoy = fecha || new Date().toISOString().slice(0, 10);

  const agregadas = new Map();
  for (const l of (lineas || [])) {
    agregadas.set(l.productoId, (agregadas.get(l.productoId) || 0) + l.cantidad);
  }

  const resultado = await prisma.$transaction(async (tx) => {
    const numeroOrden = numero || (await repo.nextDocumento(tx));
    const detalle = [];
    const insuficientes = [];

    for (const [productoId, cantidad] of agregadas) {
      const producto = await tx.producto.findUnique({ where: { id: productoId } });
      if (!producto) throw new NotFoundError(`Producto ${productoId} no encontrado`);
      const maletaActual = await repo.lockStockCantidad(tx, productoId, 'MALETA_MANTENIMIENTO');
      if (cantidad > maletaActual) {
        insuficientes.push({ productoId, disponible: maletaActual, pedido: cantidad });
        continue;
      }
      detalle.push({ producto, cantidad });
    }

    if (insuficientes.length) {
      throw new StockInsuficienteError('Stock insuficiente en Maleta', insuficientes);
    }

    for (const { producto, cantidad } of detalle) {
      await repo.ajustarStock(tx, producto.id, 'MALETA_MANTENIMIENTO', -cantidad);
      await repo.insertKardex(tx, {
        tipo: 'ORDEN_TRABAJO',
        signo: 'NEGATIVO',
        documento: numeroOrden,
        bodega: 'MALETA_MANTENIMIENTO',
        cantidad,
        valor: Number(producto.pvp),
        observacion: observacion ? `${observacion}${tecnico ? ' · ' + tecnico : ''}` : tecnico || '',
        productoId: producto.id,
        usuarioId,
        fecha: hoy,
      });
    }

    // Busca km anterior del vehículo (último registro con esa placa)
    let kmAnterior = 0;
    if (placa) {
      const ultima = await tx.ordenTrabajo.findFirst({
        where: { placa: placa.toUpperCase(), km: { not: null } },
        orderBy: { createdAt: 'desc' },
        select: { km: true },
      });
      kmAnterior = ultima?.km ?? 0;
    }

    await tx.ordenTrabajo.create({
      data: {
        numero: numeroOrden,
        placa: (placa || '').toUpperCase(),
        tecnico: tecnico || '',
        observacion: observacion || '',
        fecha: new Date(hoy),
        km: km ? Number(km) : null,
        kmAnterior: kmAnterior || null,
        svFiltroAire: svFiltroAire !== false,
        svLubricCadena: svLubricCadena !== false,
        svFrenoDelantero: svFrenoDelantero !== false,
        svFrenoTrasero: svFrenoTrasero !== false,
        svEngraseGeneral: svEngraseGeneral !== false,
        medMmDelantera: medMmDelantera != null ? Number(medMmDelantera) : null,
        medMmTrasera: medMmTrasera != null ? Number(medMmTrasera) : null,
        medBateria: medBateria != null ? Number(medBateria) : null,
        medCompresion: medCompresion != null ? Number(medCompresion) : null,
        medBujia: medBujia != null ? Number(medBujia) : null,
        svCambioAceite: !!svCambioAceite,
        svTipoAceite: svTipoAceite || null,
        svCambioTubo: !!svCambioTubo,
        svLlantaDelantera: !!svLlantaDelantera,
        svLlantaTrasera: !!svLlantaTrasera,
        svKitArrastre: !!svKitArrastre,
        fotoOdometroUrl: fotoOdometroUrl || null,
        fotoAdicionalUrl: fotoAdicionalUrl || null,
        llantaPendienteConductor: !!llantaPendienteConductor,
        usuarioId,
        detalles: {
          create: detalle.map((d) => ({ productoId: d.producto.id, cantidad: d.cantidad })),
        },
      },
    });

    return { numeroOrden, detalle, kmAnterior };
  });

  eventBus.emit('kardex.nuevo_movimiento', { tipo: 'ORDEN_TRABAJO', documento: resultado.numeroOrden });

  return {
    numero: resultado.numeroOrden,
    comprobante: {
      tipo: 'ORDEN DE TRABAJO · EGRESO MALETA',
      doc: resultado.numeroOrden,
      bodega: 'MALETA MANTENIMIENTO',
      usuario: tecnico || '',
      placa: (placa || '').toUpperCase(),
      fecha: hoy,
      obs: observacion || '',
      lines: resultado.detalle.map((d) => ({
        codigo: d.producto.codigo,
        producto: d.producto.nombre,
        cant: d.cantidad,
        val: Number(d.producto.pvp),
      })),
    },
  };
}

module.exports = { registrarOrden };

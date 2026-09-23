const service = require('../services/orden.service');
const { listarOrdenes } = require('../services/historial.service');
const { generarPdfOrden } = require('../services/pdf.service');
const prisma = require('../../config/prisma');

async function registrar(req, res, next) {
  try {
    const body = {
      ...req.body,
      lineas: (req.body.lineas || []).map((l) => ({ productoId: Number(l.productoId), cantidad: Number(l.cantidad) })),
    };
    const resultado = await service.registrarOrden(body, req.usuario.id);
    res.status(201).json(resultado);
  } catch (err) {
    next(err);
  }
}

async function listar(req, res, next) {
  try {
    const { placa, tecnico, fechaDesde, fechaHasta, pagina, limite } = req.query;
    const resultado = await listarOrdenes({
      placa, tecnico, fechaDesde, fechaHasta,
      pagina: pagina ? Number(pagina) : 1,
      limite: limite ? Number(limite) : 20,
    });
    res.json(resultado);
  } catch (err) {
    next(err);
  }
}

async function obtener(req, res, next) {
  try {
    const orden = await prisma.ordenTrabajo.findUnique({
      where: { id: Number(req.params.id) },
      include: {
        usuario: { select: { nombre: true } },
        detalles: { include: { producto: true } },
      },
    });
    if (!orden) return res.status(404).json({ message: 'Orden no encontrada' });
    res.json(orden);
  } catch (err) {
    next(err);
  }
}

async function descargarPdf(req, res, next) {
  try {
    const buffer = await generarPdfOrden(Number(req.params.id));
    const orden = await prisma.ordenTrabajo.findUnique({
      where: { id: Number(req.params.id) },
      select: { numero: true, placa: true },
    });
    res.set({
      'Content-Type': 'application/pdf',
      'Content-Disposition': `attachment; filename="OT-${orden?.numero ?? req.params.id}-${orden?.placa ?? ''}.pdf"`,
    });
    res.send(buffer);
  } catch (err) {
    next(err);
  }
}

module.exports = { registrar, listar, obtener, descargarPdf };

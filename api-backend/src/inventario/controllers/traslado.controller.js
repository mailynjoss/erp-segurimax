const service = require('../services/traslado.service');

async function registrar(req, res, next) {
  try {
    const body = { ...req.body, productoId: Number(req.body.productoId), cantidad: Number(req.body.cantidad) };
    const resultado = await service.registrarTraslado(body, req.usuario.id);
    res.status(201).json(resultado);
  } catch (err) {
    next(err);
  }
}

module.exports = { registrar };

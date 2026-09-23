const service = require('../services/compra.service');

async function registrar(req, res, next) {
  try {
    const resultado = await service.registrarCompra(req.body, req.usuario.id);
    res.status(201).json(resultado);
  } catch (err) {
    next(err);
  }
}

module.exports = { registrar };

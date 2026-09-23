const service = require('../services/productos.service');

async function listar(req, res, next) {
  try {
    res.json(await service.listarProductos(req.query.q));
  } catch (err) {
    next(err);
  }
}

async function crear(req, res, next) {
  try {
    const producto = await service.crearProducto(req.body);
    res.status(201).json(producto);
  } catch (err) {
    next(err);
  }
}

async function actualizar(req, res, next) {
  try {
    const producto = await service.actualizarProducto(Number(req.params.id), req.body);
    res.json(producto);
  } catch (err) {
    next(err);
  }
}

module.exports = { listar, crear, actualizar };

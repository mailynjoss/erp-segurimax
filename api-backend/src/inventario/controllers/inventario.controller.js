const inventarioService = require('../services/inventario.service');
const ajusteService = require('../services/ajuste.service');

async function listar(req, res, next) {
  try {
    res.json(await inventarioService.listarInventario({ q: req.query.q, filtro: req.query.filtro }));
  } catch (err) {
    next(err);
  }
}

async function ajustar(req, res, next) {
  try {
    const resultado = await ajusteService.ajustarStock(
      { productoId: Number(req.params.productoId), bodega: req.body.bodega, cantidad: Number(req.body.cantidad) },
      req.usuario.id
    );
    res.json(resultado);
  } catch (err) {
    next(err);
  }
}

module.exports = { listar, ajustar };

const service = require('../services/usuarios.service');

async function listar(req, res, next) {
  try { res.json(await service.listar()); } catch (e) { next(e); }
}
async function crear(req, res, next) {
  try { res.status(201).json(await service.crear(req.body)); } catch (e) { next(e); }
}
async function actualizar(req, res, next) {
  try { res.json(await service.actualizar(Number(req.params.id), req.body)); } catch (e) { next(e); }
}
async function cambiarPassword(req, res, next) {
  try { res.json(await service.cambiarPassword(Number(req.params.id), req.body)); } catch (e) { next(e); }
}
async function eliminar(req, res, next) {
  try { res.json(await service.eliminar(Number(req.params.id))); } catch (e) { next(e); }
}

module.exports = { listar, crear, actualizar, cambiarPassword, eliminar };

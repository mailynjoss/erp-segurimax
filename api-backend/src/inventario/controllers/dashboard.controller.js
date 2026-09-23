const service = require('../services/dashboard.service');

async function obtener(req, res, next) {
  try {
    res.json(await service.obtenerDashboard());
  } catch (err) {
    next(err);
  }
}

module.exports = { obtener };

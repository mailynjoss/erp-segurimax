const service = require('../services/kardex.service');

async function listar(req, res, next) {
  try {
    const { tipo, q, page, pageSize } = req.query;
    res.json(await service.listarKardex({ tipo, q, page: Number(page) || 1, pageSize: Number(pageSize) || 50 }));
  } catch (err) {
    next(err);
  }
}

async function exportar(req, res, next) {
  try {
    const csv = await service.exportarCSV();
    res.setHeader('Content-Type', 'text/csv; charset=utf-8');
    res.setHeader('Content-Disposition', 'attachment; filename="kardex.csv"');
    res.send(csv);
  } catch (err) {
    next(err);
  }
}

async function comprobante(req, res, next) {
  try {
    res.json(await service.obtenerComprobante(Number(req.params.id)));
  } catch (err) {
    next(err);
  }
}

module.exports = { listar, exportar, comprobante };

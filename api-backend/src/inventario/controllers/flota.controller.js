const svc = require('../services/flota.service');

// ── Vehículos ──────────────────────────────────────────────────────────────

async function listarVehiculos(req, res, next) {
  try {
    const data = await svc.listarVehiculos(req.query);
    res.json(data);
  } catch (e) { next(e); }
}

async function obtenerVehiculo(req, res, next) {
  try {
    const data = await svc.obtenerVehiculo(req.params.id);
    res.json(data);
  } catch (e) { next(e); }
}

async function crearVehiculo(req, res, next) {
  try {
    const data = await svc.crearVehiculo(req.body);
    res.status(201).json(data);
  } catch (e) { next(e); }
}

async function actualizarVehiculo(req, res, next) {
  try {
    const data = await svc.actualizarVehiculo(req.params.id, req.body);
    res.json(data);
  } catch (e) { next(e); }
}

async function historialAsignaciones(req, res, next) {
  try {
    const data = await svc.historialAsignaciones(req.params.id);
    res.json(data);
  } catch (e) { next(e); }
}

// ── Cooperativas ───────────────────────────────────────────────────────────

async function listarCooperativas(req, res, next) {
  try {
    const data = await svc.listarCooperativas();
    res.json(data);
  } catch (e) { next(e); }
}

async function crearCooperativa(req, res, next) {
  try {
    const data = await svc.crearCooperativa(req.body);
    res.status(201).json(data);
  } catch (e) { next(e); }
}

// ── Agencias ───────────────────────────────────────────────────────────────

async function listarAgencias(req, res, next) {
  try {
    const data = await svc.listarAgencias(req.params.cooperativaId);
    res.json(data);
  } catch (e) { next(e); }
}

async function crearAgencia(req, res, next) {
  try {
    const data = await svc.crearAgencia(req.params.cooperativaId, req.body);
    res.status(201).json(data);
  } catch (e) { next(e); }
}

// ── Asignaciones ───────────────────────────────────────────────────────────

async function registrarAsignacion(req, res, next) {
  try {
    const data = await svc.registrarAsignacion(req.body, req.usuario?.id);
    res.status(201).json(data);
  } catch (e) { next(e); }
}

module.exports = {
  listarVehiculos,
  obtenerVehiculo,
  crearVehiculo,
  actualizarVehiculo,
  historialAsignaciones,
  listarCooperativas,
  crearCooperativa,
  listarAgencias,
  crearAgencia,
  registrarAsignacion,
};

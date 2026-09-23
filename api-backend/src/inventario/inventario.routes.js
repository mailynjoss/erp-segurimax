const express = require('express');
const productosCtrl = require('./controllers/productos.controller');
const inventarioCtrl = require('./controllers/inventario.controller');
const dashboardCtrl = require('./controllers/dashboard.controller');
const compraCtrl = require('./controllers/compra.controller');
const trasladoCtrl = require('./controllers/traslado.controller');
const ordenCtrl = require('./controllers/orden.controller');
const kardexCtrl = require('./controllers/kardex.controller');
const usuariosCtrl = require('./controllers/usuarios.controller');
const flotaCtrl = require('./controllers/flota.controller');

const router = express.Router();

// ── Productos ───────────────────────────────────────────
router.get('/productos', productosCtrl.listar);
router.post('/productos', productosCtrl.crear);
router.patch('/productos/:id', productosCtrl.actualizar);

// ── Inventario / Stock ─────────────────────────────────
router.get('/inventario', inventarioCtrl.listar);
router.patch('/inventario/:productoId/ajuste', inventarioCtrl.ajustar);

// ── Dashboard ─────────────────────────────────────────
router.get('/dashboard', dashboardCtrl.obtener);

// ── Movimientos ────────────────────────────────────────
router.post('/compras', compraCtrl.registrar);
router.post('/traslados', trasladoCtrl.registrar);

// ── Órdenes de trabajo ─────────────────────────────────
router.get('/ordenes', ordenCtrl.listar);
router.post('/ordenes', ordenCtrl.registrar);
router.get('/ordenes/:id', ordenCtrl.obtener);
router.get('/ordenes/:id/pdf', ordenCtrl.descargarPdf);

// ── Kardex ─────────────────────────────────────────────
router.get('/kardex', kardexCtrl.listar);
router.get('/kardex/export', kardexCtrl.exportar);
router.get('/kardex/:id/comprobante', kardexCtrl.comprobante);

// ── Flota ──────────────────────────────────────────────
router.get('/vehiculos', flotaCtrl.listarVehiculos);
router.post('/vehiculos', flotaCtrl.crearVehiculo);
router.get('/vehiculos/:id', flotaCtrl.obtenerVehiculo);
router.patch('/vehiculos/:id', flotaCtrl.actualizarVehiculo);
router.get('/vehiculos/:id/historial', flotaCtrl.historialAsignaciones);

router.get('/cooperativas', flotaCtrl.listarCooperativas);
router.post('/cooperativas', flotaCtrl.crearCooperativa);
router.get('/cooperativas/:cooperativaId/agencias', flotaCtrl.listarAgencias);
router.post('/cooperativas/:cooperativaId/agencias', flotaCtrl.crearAgencia);

router.post('/asignaciones', flotaCtrl.registrarAsignacion);

// ── Usuarios (solo ADMIN) ──────────────────────────────
router.get('/usuarios', usuariosCtrl.listar);
router.post('/usuarios', usuariosCtrl.crear);
router.patch('/usuarios/:id', usuariosCtrl.actualizar);
router.patch('/usuarios/:id/password', usuariosCtrl.cambiarPassword);
router.delete('/usuarios/:id', usuariosCtrl.eliminar);

module.exports = router;

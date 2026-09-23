const { EventEmitter } = require('events');

/**
 * Bus de eventos del ERP. Inventario emite 'kardex.nuevo_movimiento' tras cada
 * operación exitosa; Contabilidad/Facturación se suscriben aquí cuando existan,
 * sin que Inventario necesite conocerlas (ver docs/ARQUITECTURA.md).
 */
const erpEventBus = new EventEmitter();

module.exports = erpEventBus;

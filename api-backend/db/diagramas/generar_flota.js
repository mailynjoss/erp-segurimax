#!/usr/bin/env node
'use strict';
/* Genera docs/PLANO_FLOTA.html: el mismo plano que PLANO_BD.html (misma plantilla,
   mismos colores y notas) pero solo con el esquema flota.
   Toma los datos ya generados en docs/PLANO_BD.html, así que no necesita la base viva.
   Primero: npm run plano   (si cambió el DDL)   →   luego: node db/diagramas/generar_flota.js */
const fs = require('fs');
const path = require('path');

const AQUI = __dirname;
const DOCS = path.join(AQUI, '..', '..', '..', 'docs');

const completo = fs.readFileSync(path.join(DOCS, 'PLANO_BD.html'), 'utf8');
const ini = completo.indexOf('const DATA = ') + 'const DATA = '.length;
const fin = completo.indexOf('};\n', ini) + 1;
const data = JSON.parse(completo.slice(ini, fin));

const tablas = data.tables.filter(t => t.ns === 'flota');
const nombres = new Set(tablas.map(t => `flota.${t.name}`));
const out = { ...data, tables: tablas, refs: data.refs.filter(r => nombres.has(r.from) && nombres.has(r.to)) };
for (const k of Object.keys(out)) {
  if (Array.isArray(out[k]) && k !== 'tables' && k !== 'refs' && out[k].length && out[k][0] && out[k][0].ns) {
    out[k] = out[k].filter(x => x.ns === 'flota');
  }
}

let html = fs.readFileSync(path.join(AQUI, 'plantilla.html'), 'utf8');

// una sola banda (flota) y solo sus tablas, conservando columna/fila del plano principal
html = html.replace(/const BANDAS = \[[\s\S]*?\n\];/, `const BANDAS = [
  ['flota', 'con qué unidades', 0, 0,
   'Vehículos y conductores con sus documentos, asignación a agencias, GPS (Traccar), viajes, combustible y mantenimiento.'],
];`);
const pos = [...html.matchAll(/'flota\.(\w+)'\s*:\s*\[4,(\d+),(\d+)\]/g)]
  .map(m => `  'flota.${m[1]}'`.padEnd(34) + `: [0,${m[2]},${m[3]}],`).join('\n');
html = html.replace(/const POS = \{[\s\S]*?\n\};/, `const POS = {\n${pos}\n};`);

// pasillos y separaciones van indexados por banda: aquí flota es la banda 0
html = html.replace(/const GUTS = \[[\s\S]*?\n\];/, 'const GUTS = [[250,250,240]];');
html = html.replace("{'3.1':52, '4.1':64}", "{'0.1':64}");

html = html.replace('<b>Plano de SERLOGIN</b>', '<b>Plano de FLOTA</b>');
html = html.replace('`serlogin_erp · ${DATA.tables.length}', '`esquema flota · ${DATA.tables.length}');
html = html.replace('<title>Plano de SERLOGIN ERP</title>', '<title>Plano del esquema FLOTA — SERLOGIN ERP</title>');
out.generado = new Date().toISOString().slice(0, 10);
html = html.replace('/*__DATA__*/', JSON.stringify(out));

const destino = path.join(DOCS, 'PLANO_FLOTA.html');
fs.writeFileSync(destino, html);
console.log(`docs/PLANO_FLOTA.html · ${tablas.length} tablas · ${out.refs.length} FK internas · ${(html.length / 1024).toFixed(0)} kB`);

#!/usr/bin/env node
'use strict';
/* Genera docs/central/PLANO_BD_CENTRAL.html leyendo el catálogo de serlogin_central
   (la base de identidad, compartida por varios sistemas) en el contenedor
   que está corriendo. Hermano de generar.js, que hace lo mismo para
   serlogin_erp; no toca docs/CONTEXTO_BD_IA.md, que es solo del negocio.

     node db/diagramas/generar_central.js              (consulta el contenedor serlogin_db)
     node db/diagramas/generar_central.js --from x.json

   El catálogo da la estructura, notas_central.js da el porqué,
   plantilla_central.html el motor. Avisa si una tabla nueva quedó sin
   sitio en POS o sin nota. */

const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const AQUI = __dirname;
const CONTENEDOR = process.env.SERLOGIN_DB_CONTAINER || 'serlogin_db';

const DESDE_ARCHIVO = process.argv.indexOf('--from');

function psql(archivoSql) {
  return execFileSync(
    'docker',
    ['exec', '-i', CONTENEDOR, 'psql', '-U', 'postgres', '-d', 'serlogin_central'],
    { input: fs.readFileSync(path.join(AQUI, archivoSql), 'utf8'), encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 }
  );
}

function leerCatalogo() {
  if (DESDE_ARCHIVO !== -1 && process.argv[DESDE_ARCHIVO + 1]) {
    return fs.readFileSync(process.argv[DESDE_ARCHIVO + 1], 'utf8');
  }
  return psql('catalogo_central.sql');
}

// psql imprime "Output format is unaligned." antes del resultado
const crudo = leerCatalogo();
const json = crudo.slice(crudo.indexOf('{'));
const data = JSON.parse(json);

const notas = require('./notas_central.js');

let sinNota = 0;
for (const t of data.tables) {
  const k = `${t.ns}.${t.name}`;
  const n = notas[k];
  if (!n) { sinNota++; console.warn(`  sin nota: ${k}`); continue; }
  t.note = n.note || '';
  for (const c of t.cols) {
    if (n.cols && n.cols[c.n]) c.c = n.cols[c.n];
  }
}

// las claves de POS viven en la plantilla; se leen de ahí para poder validar
const plantilla = fs.readFileSync(path.join(AQUI, 'plantilla_central.html'), 'utf8');
const bloquePos = plantilla.slice(plantilla.indexOf('const POS = {'), plantilla.indexOf('};', plantilla.indexOf('const POS = {')));
const colocadas = new Set([...bloquePos.matchAll(/'(\w+\.\w+)'\s*:/g)].map(m => m[1]));
const enBase = new Set(data.tables.map(t => `${t.ns}.${t.name}`));

const huerfanas = [...enBase].filter(k => !colocadas.has(k));
const fantasmas = [...colocadas].filter(k => !enBase.has(k));
if (huerfanas.length) console.warn(`  sin sitio en POS (no se dibujan): ${huerfanas.join(', ')}`);
if (fantasmas.length) console.warn(`  en POS pero no en la base: ${fantasmas.join(', ')}`);

data.generado = new Date().toISOString().slice(0, 10);

const salida = plantilla.replace('/*__DATA__*/', JSON.stringify(data));
const carpeta = path.join(AQUI, '..', '..', '..', 'docs', 'central');
fs.mkdirSync(carpeta, { recursive: true });
const destino = path.join(carpeta, 'PLANO_BD_CENTRAL.html');
fs.writeFileSync(destino, salida);

const hub = data.refs.filter(r => r.to === 'central.organizacion').length;
const actor = data.refs.filter(r => r.to === 'central.usuario' && r.fromCols !== 'usuario_id').length;
console.log(
  `docs/central/PLANO_BD_CENTRAL.html · ${data.tables.length} tablas · ${data.refs.length} FK ` +
  `(${hub} org + ${actor} autoría no se cablean; ${data.refs.length - hub - actor} dibujadas) ` +
  `· ${sinNota ? sinNota + ' sin nota' : 'todas anotadas'} · ${(salida.length / 1024).toFixed(0)} kB`
);

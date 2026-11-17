#!/usr/bin/env node
'use strict';
/* Genera docs/PLANO_BD.html y la referencia de tablas de docs/CONTEXTO_BD_IA.md
   leyendo el catálogo de la base que está corriendo.

     node db/diagramas/generar.js              (consulta el contenedor serlogin_db)
     node db/diagramas/generar.js --from x.json

   El catálogo da la estructura; notas.js da el porqué; plantilla.html el motor.
   Avisa si una tabla nueva quedó sin sitio en POS o sin nota: es la forma de
   que el plano no se desincronice en silencio cuando cambie el DDL. */

const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const AQUI = __dirname;
const CONTENEDOR = process.env.SERLOGIN_DB_CONTAINER || 'serlogin_db';

const DESDE_ARCHIVO = process.argv.indexOf('--from');

function psql(archivoSql) {
  return execFileSync(
    'docker',
    ['exec', '-i', CONTENEDOR, 'psql', '-U', 'postgres', '-d', 'serlogin_erp'],
    { input: fs.readFileSync(path.join(AQUI, archivoSql), 'utf8'), encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 }
  );
}

function leerCatalogo() {
  if (DESDE_ARCHIVO !== -1 && process.argv[DESDE_ARCHIVO + 1]) {
    return fs.readFileSync(process.argv[DESDE_ARCHIVO + 1], 'utf8');
  }
  return psql('catalogo.sql');
}

// psql imprime "Output format is unaligned." antes del resultado
const crudo = leerCatalogo();
const json = crudo.slice(crudo.indexOf('{'));
const data = JSON.parse(json);

const notas = require('./notas.js');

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
const plantilla = fs.readFileSync(path.join(AQUI, 'plantilla.html'), 'utf8');
const bloquePos = plantilla.slice(plantilla.indexOf('const POS = {'), plantilla.indexOf('};', plantilla.indexOf('const POS = {')));
const colocadas = new Set([...bloquePos.matchAll(/'(\w+\.\w+)'\s*:/g)].map(m => m[1]));
const enBase = new Set(data.tables.map(t => `${t.ns}.${t.name}`));

const huerfanas = [...enBase].filter(k => !colocadas.has(k));
const fantasmas = [...colocadas].filter(k => !enBase.has(k));
if (huerfanas.length) console.warn(`  sin sitio en POS (no se dibujan): ${huerfanas.join(', ')}`);
if (fantasmas.length) console.warn(`  en POS pero no en la base: ${fantasmas.join(', ')}`);

data.generado = new Date().toISOString().slice(0, 10);

const salida = plantilla.replace('/*__DATA__*/', JSON.stringify(data));
const destino = path.join(AQUI, '..', '..', '..', 'docs', 'PLANO_BD.html');
fs.writeFileSync(destino, salida);

/* ── referencia de tablas para docs/CONTEXTO_BD_IA.md ──────────────
   Se reescribe solo lo que hay entre los marcadores GENERADO; el resto del
   documento es texto a mano. Necesita la base viva (no funciona con --from). */
const DOC_IA = path.join(AQUI, '..', '..', '..', 'docs', 'CONTEXTO_BD_IA.md');
if (DESDE_ARCHIVO === -1 && fs.existsSync(DOC_IA)) {
  const secciones = {};
  let actual = null;
  for (const linea of psql('reglas.sql').split(/\r?\n/)) {
    if (linea.startsWith('### ')) { actual = linea.slice(4); secciones[actual] = []; continue; }
    if (actual && (linea.includes(' | ') || linea.includes(' -> '))) {
      secciones[actual].push(linea);
    }
  }
  const limpiar = s => s.replace(/::(text|numeric)/g, '').replace(/^CHECK \(\((.*)\)\)$/, '$1');

  const fkDe = new Map(data.refs.map(r => [`${r.from}|${r.fromCols}`, r.to]));
  const esquemas = ['registry', 'comun', 'comercial', 'clientes', 'inventario', 'flota', 'ordenes', 'incidentes'];
  let md = '';
  for (const ns of esquemas) {
    md += `\n### ${ns}\n\n\`\`\`text\n`;
    for (const t of data.tables.filter(x => x.ns === ns)) {
      md += `${ns}.${t.name} — ${t.note}\n`;
      for (const c of t.cols) {
        const partes = [c.n, c.t.replace('timestamp with time zone', 'timestamptz')];
        if (c.pk) partes.push('PK');
        if (c.nn && !c.pk) partes.push('NN');
        if (c.uq) partes.push('UQ');
        const to = fkDe.get(`${ns}.${t.name}|${c.n}`);
        if (to) partes.push('→ ' + to);
        if (c.gen) partes.push('GENERADA');
        md += '  ' + partes.join(' ') + '\n';
      }
      md += '\n';
    }
    md = md.trimEnd() + '\n```\n';
  }

  md += '\n## Valores permitidos (CHECK)\n\n```text\n';
  for (const l of secciones['CHECK'] || []) {
    const [tabla, def] = l.split(' | ');
    const e = limpiar(def).match(/^\(?(\w+) = ANY \(ARRAY\[(.*)\]\)\)?$/);
    md += e ? `${tabla}.${e[1]}: ${e[2].replace(/'/g, '').split(', ').join(' | ')}\n`
            : `${tabla}: ${limpiar(def)}\n`;
  }
  md += '```\n\n## Índices únicos\n\n```text\n';
  for (const l of secciones['UNIQUE'] || []) md += l.replace(' | ', ' ') + '\n';
  md += '```\n\n## Borrado en cascada (ON DELETE CASCADE)\n\n```text\n';
  for (const l of secciones['ON DELETE CASCADE'] || []) {
    const m = l.match(/^(\S+) -> FOREIGN KEY \((\w+)\) REFERENCES ([\w.]+)/);
    if (m) md += `${m[1]}.${m[2]} → ${m[3]}\n`;
  }
  md += '```\n\n## Triggers (además de set_updated_at)\n\n```text\n';
  for (const l of secciones['TRIGGERS'] || []) md += l + '\n';
  md += '```\n';

  const doc = fs.readFileSync(DOC_IA, 'utf8');
  const ini = '<!-- GENERADO:INICIO -->', fin = '<!-- GENERADO:FIN -->';
  const a = doc.indexOf(ini), b = doc.indexOf(fin);
  if (a === -1 || b === -1) {
    console.warn('  docs/CONTEXTO_BD_IA.md: faltan los marcadores GENERADO, no se actualizó');
  } else {
    fs.writeFileSync(DOC_IA, doc.slice(0, a + ini.length) + '\n' + md + doc.slice(b));
    console.log(`docs/CONTEXTO_BD_IA.md · referencia regenerada · ${(fs.statSync(DOC_IA).size / 1024).toFixed(0)} kB`);
  }
}

const hub = data.refs.filter(r => r.to === 'registry.organizacion').length;
const actor = data.refs.filter(r => r.to === 'registry.usuario' && r.fromCols !== 'usuario_id').length;
console.log(
  `docs/PLANO_BD.html · ${data.tables.length} tablas · ${data.refs.length} FK ` +
  `(${hub} org + ${actor} autoría no se cablean; ${data.refs.length - hub - actor} dibujadas) ` +
  `· ${sinNota ? sinNota + ' sin nota' : 'todas anotadas'} · ${(salida.length / 1024).toFixed(0)} kB`
);

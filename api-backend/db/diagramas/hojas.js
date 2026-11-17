#!/usr/bin/env node
'use strict';
/* Imprime docs/PLANO_BD.html en hojas A4 horizontales para pegarlas y armar un
   solo plano grande. Papel blanco, texto negro y gris oscuro, sin tintes claros.

     node db/diagramas/hojas.js              3 columnas x 4 filas (12 hojas)
     node db/diagramas/hojas.js 4x4          otra rejilla; la escala se calcula sola
     node db/diagramas/hojas.js --k 0.8      fija la escala y calcula cuántas hojas
     node db/diagramas/hojas.js --cols       con todas las columnas de cada tabla
     node db/diagramas/hojas.js --sin-pdf    solo el HTML
     node db/diagramas/hojas.js --central    el plano de serlogin_central (PLANO_BD_CENTRAL_HOJAS.*)

   Escribe docs/PLANO_BD_HOJAS.html y docs/PLANO_BD_HOJAS.pdf.
   Usa Edge o Chrome sin ventana: primero vuelca el dibujo ya construido
   (plantilla.html#captura&volcar) y luego arma las hojas como HTML estático, así
   la impresión no ejecuta ningún script. Antes de correrlo: npm run plano.
   No hay hoja de portada: cada hoja lleva abajo su número, la leyenda y un mapa de
   dónde va. Repite 8 mm de la vecina para superponer y pegar. */

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { pathToFileURL } = require('url');

const AQUI = __dirname;
const DOCS = path.join(AQUI, '..', '..', '..', 'docs');
const args = process.argv.slice(2);
const central = args.includes('--central');
const SUFIJO = central ? '_CENTRAL' : '';
const BASE = central ? 'serlogin_central' : 'serlogin_erp';
const CARPETA = central ? path.join(DOCS, 'central') : DOCS;   // cada base en su carpeta; el negocio sigue en docs/
fs.mkdirSync(CARPETA, { recursive: true });
const PLANO = path.join(CARPETA, `PLANO_BD${SUFIJO}.html`);
const PLANTILLA = path.join(AQUI, central ? 'plantilla_central.html' : 'plantilla.html');
const SALIDA_HTML = path.join(CARPETA, `PLANO_BD${SUFIJO}_HOJAS.html`);
const SALIDA_PDF = path.join(CARPETA, `PLANO_BD${SUFIJO}_HOJAS.pdf`);

const rejilla = args.find(a => /^\d+x\d+$/.test(a));
const iK = args.indexOf('--k');
const escalaFija = iK !== -1 ? parseFloat(args[iK + 1]) : null;
const conColumnas = args.includes('--cols');
const sinPdf = args.includes('--sin-pdf');

// área de dibujo de cada hoja: 283 x 190 mm; la repetición con la vecina es de 8 mm
const MM = 96 / 25.4;
const AW = 283 * MM, AH = 190 * MM, OV = 8 * MM, SX = AW - OV, SY = AH - OV;

function buscarNavegador() {
  const c = [
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    '/usr/bin/microsoft-edge', '/usr/bin/google-chrome', '/usr/bin/chromium',
  ];
  return c.find(p => fs.existsSync(p));
}
const NAV = buscarNavegador();
if (!NAV) { console.error('No encontré Edge ni Chrome.'); process.exit(1); }
if (!fs.existsSync(PLANO)) { console.error(`Falta ${path.basename(PLANO)}: corre antes npm run ${central ? 'plano:central' : 'plano'}.`); process.exit(1); }

function navegador(extra, hash, tiempo) {
  const perfil = fs.mkdtempSync(path.join(os.tmpdir(), 'plano-'));
  const r = spawnSync(NAV, [
    '--headless=new', '--disable-gpu', '--no-first-run', `--user-data-dir=${perfil}`,
    '--virtual-time-budget=8000', ...extra, pathToFileURL(hash.file).href + hash.frag,
  ], { encoding: 'utf8', maxBuffer: 512 * 1024 * 1024, timeout: tiempo });
  try { fs.rmSync(perfil, { recursive: true, force: true }); } catch (e) { /* queda en %TEMP% */ }
  if (r.error || r.status !== 0) {
    throw new Error(`El navegador no terminó (${r.error ? r.error.message : 'código ' + r.status}).`);
  }
  return r.stdout;
}

// 1. volcar el dibujo ya construido (con la tipografía y los colores de papel)
const dom = navegador(['--dump-dom'], { file: PLANO, frag: '#captura&volcar' + (conColumnas ? '&cols' : '') }, 90000);
const m = /<script id="volcado" type="text\/plain">([\s\S]*?)<\/script>/.exec(dom);
if (!m) { console.error('El plano no produjo el volcado. ¿Se regeneró con la plantilla nueva (npm run plano / plano:central)?'); process.exit(1); }
const V = JSON.parse(m[1].replace(/<\\\/script/g, '</script'));

// 2. rejilla y escala
const x0 = -V.geo.izq, y0 = -V.geo.tit - 10;
const anchoP = V.geo.maxX + V.geo.izq + 40;
const altoP = V.geo.maxY + V.geo.valle + V.geo.tit + 20;
let C, R, k;
if (escalaFija) {
  k = escalaFija;
  C = Math.max(1, Math.ceil((anchoP * k - OV) / SX));
  R = Math.max(1, Math.ceil((altoP * k - OV) / SY));
} else {
  [C, R] = (rejilla || (central ? '3x2' : '3x4')).split('x').map(Number);
  k = Math.min((C * SX + OV) / anchoP, (R * SY + OV) / altoP);
}

// 3. HTML estático
const plantilla = fs.readFileSync(PLANTILLA, 'utf8');
const estilo = /<style>([\s\S]*?)<\/style>/.exec(plantilla)[1];
const fuentes = (plantilla.match(/<link[^>]+fonts\.[^>]+>/g) || []).join('\n');

const chips = V.bandas.map(b => `<span style="--c:var(--s-${b[0]})"><i></i>${b[0]}</span>`).join('');
const clave = '<b>PK</b> primaria · <b>FK</b> foránea · <b>U</b> único · <b>T</b> org. · <b>A</b> autor · línea continua: mismo esquema · punteada: entre esquemas';

let hojas = '';
for (let r = 0; r < R; r++) {
  for (let c = 0; c < C; c++) {
    const n = r * C + c + 1;
    const tx = (-c * SX - x0 * k).toFixed(2), ty = (-r * SY - y0 * k).toFixed(2);
    let mapa = '';
    for (let i = 1; i <= C * R; i++) mapa += `<u${i === n ? ' class="aqui"' : ''}>${i}</u>`;
    hojas += `<section class="hoja"><div class="lienzo"><div class="clon" style="transform:translate(${tx}px,${ty}px) scale(${k.toFixed(5)})">${V.stage}</div></div>` +
      `<div class="pie"><span class="quien">Plano ${BASE} · hoja <b>${n}</b> de ${C * R} · fila ${r + 1}, col. ${c + 1}<br>recorta por la línea y superpón 8 mm con la vecina</span>` +
      `<span class="chips">${chips}</span><span class="clave">${clave}</span>` +
      `<span class="mapa" style="grid-template-columns:repeat(${C},4.2mm)">${mapa}</span></div></section>\n`;
  }
}

const html = `<!doctype html>
<html lang="es"><head><meta charset="utf-8"><title>Plano de ${BASE} en hojas</title>
${fuentes}
<style>${estilo}
.clon{position:absolute;top:0;left:0;transform-origin:0 0}
@media screen{.hoja{margin:0 auto 10mm;box-shadow:0 1px 8px rgba(0,0,0,.3)} body.hojas{background:#bbb}}
</style></head>
<body class="hojas imprimir"><div id="hojas">
${hojas}</div></body></html>`;
fs.writeFileSync(SALIDA_HTML, html);
console.log(`${path.relative(path.join(DOCS, '..'), SALIDA_HTML).split(path.sep).join('/')} · ${C * R} hojas (${C}×${R}) · escala ${Math.round(k * 100)} % · ${(html.length / 1024 / 1024).toFixed(1)} MB`);

// 4. PDF. Si el anterior está abierto en un visor, Windows no deja sobrescribirlo y el navegador
//    termina "bien" sin escribir nada: en ese caso se guarda con la hora en el nombre.
function destinoPdf() {
  if (!fs.existsSync(SALIDA_PDF)) return SALIDA_PDF;
  try { fs.closeSync(fs.openSync(SALIDA_PDF, 'r+')); fs.unlinkSync(SALIDA_PDF); return SALIDA_PDF; }
  catch (e) {
    const h = new Date().toTimeString().slice(0, 5).replace(':', '');
    return SALIDA_PDF.replace(/\.pdf$/, `_${h}.pdf`);
  }
}
if (!sinPdf) {
  const pdf = destinoPdf();
  navegador(['--no-pdf-header-footer', `--print-to-pdf=${pdf}`], { file: SALIDA_HTML, frag: '' }, 240000);
  if (!fs.existsSync(pdf)) { console.error('El navegador no escribió el PDF.'); process.exit(1); }
  const t = fs.readFileSync(pdf).toString('latin1');
  const paginas = (t.match(/\/Type\s*\/Page[^s]/g) || []).length;
  console.log(`${path.relative(path.join(DOCS, '..'), pdf).split(path.sep).join('/')} · ${paginas} páginas (esperadas ${C * R}) · ${(fs.statSync(pdf).size / 1024).toFixed(0)} kB`);
}

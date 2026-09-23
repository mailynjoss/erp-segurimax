#!/usr/bin/env node
'use strict';
/* Exporta el plano a Word: docs/PLANO_BD.docx (y la vista general en docs/PLANO_BD.png).

     npm run plano        (primero: regenera docs/PLANO_BD.html desde la base)
     npm run plano:word

   Toma capturas del plano con Chrome o Edge sin ventana, en alta resolución para
   que en Word se pueda hacer zoom y leer las columnas. Los datos (tablas, notas,
   colores y descripciones de los esquemas) se leen del propio PLANO_BD.html, así
   el Word dice exactamente lo mismo que el plano. */

const fs = require('fs');
const os = require('os');
const path = require('path');
const { pathToFileURL } = require('url');
const { execFileSync } = require('child_process');
const {
  Document, Packer, Paragraph, TextRun, HeadingLevel, ImageRun, Table, TableRow,
  TableCell, WidthType, PageOrientation, ShadingType, AlignmentType,
} = require('docx');

const DOCS = path.join(__dirname, '..', '..', '..', 'docs');
const HTML = path.join(DOCS, 'PLANO_BD.html');
if (!fs.existsSync(HTML)) {
  console.error('No existe docs/PLANO_BD.html. Corre primero: npm run plano');
  process.exit(1);
}
const html = fs.readFileSync(HTML, 'utf8');

/* ── datos del plano ── */
const DATA = JSON.parse(html.match(/const DATA = (\{.*\});\n/)[1]);
const BANDAS = new Function('return [' + html.split('const BANDAS = [')[1].split('\n];')[0] + ']')();
const COLOR = {};
for (const [, ns, hex] of html.matchAll(/--s-(\w+):#([0-9A-Fa-f]{6})/g)) {
  if (!COLOR[ns]) COLOR[ns] = hex.toUpperCase();   // el primer bloque es el tema claro
}

/* ── capturas ── */
function navegador() {
  const candidatos = [
    process.env.CHROME_PATH,
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    '/usr/bin/google-chrome', '/usr/bin/chromium',
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  ];
  const ruta = candidatos.find(p => p && fs.existsSync(p));
  if (!ruta) {
    console.error('No encontré Chrome ni Edge. Indica la ruta con la variable CHROME_PATH.');
    process.exit(1);
  }
  return ruta;
}
const CHROME = navegador();
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), 'plano-word-'));

function capturar(nombre, hash, ancho, alto) {
  const salida = path.join(TMP, nombre + '.png');
  // perfil nuevo en cada captura: reutilizar uno bloqueado deja a Chrome colgado
  const perfil = fs.mkdtempSync(path.join(TMP, 'perfil-'));
  execFileSync(CHROME, [
    '--headless', '--disable-gpu', '--no-sandbox', '--hide-scrollbars',
    `--user-data-dir=${perfil}`, `--window-size=${ancho},${alto}`,
    '--force-device-scale-factor=1', '--virtual-time-budget=6000',
    `--screenshot=${salida}`, pathToFileURL(HTML).href + '#' + hash,
  ], { stdio: 'pipe', timeout: 180000 });
  process.stdout.write(`  captura ${nombre}\n`);
  return fs.readFileSync(salida);
}
const tamPng = buf => ({ w: buf.readUInt32BE(16), h: buf.readUInt32BE(20) });

console.log('Capturando el plano…');
const general = capturar('general', 'captura', 4200, 3000);
const porEsquema = {};
for (const [ns] of BANDAS) porEsquema[ns] = capturar(ns, `captura&esquema=${ns}`, 2600, 1500);

/* ── documento ── */
// A4 horizontal con márgenes de 1,5 cm: ~26,7 cm útiles, unos 1000 px a 96 ppp
const ANCHO_MAX = 1000;
function imagen(buf, altoMax) {
  const { w, h } = tamPng(buf);
  const k = Math.min(ANCHO_MAX / w, altoMax / h);
  return new Paragraph({
    alignment: AlignmentType.CENTER,
    children: [new ImageRun({ type: 'png', data: buf, transformation: { width: Math.round(w * k), height: Math.round(h * k) } })],
  });
}
const texto = (t, op = {}) => new Paragraph({ spacing: { after: 120 }, ...op.p, children: [new TextRun({ text: t, ...op.r })] });
const celda = (children, op = {}) => new TableCell({
  children: Array.isArray(children) ? children : [children],
  margins: { top: 60, bottom: 60, left: 100, right: 100 },
  ...op,
});
const fondo = hex => ({ type: ShadingType.CLEAR, color: 'auto', fill: hex });
// versión clara del color del esquema, para cabeceras de tabla
const aclarar = (hex, t = 0.85) => {
  const n = parseInt(hex, 16);
  const c = s => Math.round(((n >> s) & 255) + (255 - ((n >> s) & 255)) * t).toString(16).padStart(2, '0');
  return (c(16) + c(8) + c(0)).toUpperCase();
};

const hoy = new Date().toISOString().slice(0, 10);
const version = (html.match(/Versión: ([\d.]+)/) || [])[1];
const hijos = [];

hijos.push(new Paragraph({ heading: HeadingLevel.TITLE, children: [new TextRun({ text: 'Plano de la base de datos — SERLOGIN ERP' })] }));
hijos.push(texto(`${DATA.tables.length} tablas en ${BANDAS.length} esquemas · ${DATA.refs.length} relaciones · generado el ${hoy} desde la base serlogin_erp`, { r: { color: '61736B' } }));

hijos.push(new Paragraph({ heading: HeadingLevel.HEADING_2, children: [new TextRun('Cómo leer el plano')] }));
hijos.push(texto('Cada esquema tiene su color: el fondo del bloque, el borde de sus tablas y las líneas que salen de ellas.'));
hijos.push(texto('Cada tarjeta es una tabla. PK es la clave primaria, FK una clave foránea y U un valor único. T apunta a la organización dueña del dato y A guarda quién hizo la acción; esas dos relaciones no se dibujan porque están en casi todas las tablas.'));
hijos.push(texto('En las líneas: una doble barra significa "uno y solo uno", un círculo con barra "cero o uno" y la pata de gallo "muchos". Línea continua: relación dentro del mismo esquema. Punteada: entre esquemas.'));

hijos.push(new Paragraph({ heading: HeadingLevel.HEADING_2, children: [new TextRun('Esquemas')] }));
hijos.push(new Table({
  width: { size: 100, type: WidthType.PERCENTAGE },
  columnWidths: [500, 2300, 1100, 11200],
  rows: [
    new TableRow({ tableHeader: true, children: ['', 'Esquema', 'Tablas', 'Qué contiene'].map(t =>
      celda(new Paragraph({ children: [new TextRun({ text: t, bold: true })] }), { shading: fondo('EEF2F0') })) }),
    ...BANDAS.map(([ns, , , , desc]) => new TableRow({ children: [
      celda(new Paragraph(''), { shading: fondo(COLOR[ns]) }),
      celda(new Paragraph({ children: [new TextRun({ text: ns, bold: true, color: COLOR[ns], font: 'Consolas' })] })),
      celda(new Paragraph(String(DATA.tables.filter(t => t.ns === ns).length))),
      celda(new Paragraph(desc)),
    ] })),
  ],
}));

hijos.push(new Paragraph({ heading: HeadingLevel.HEADING_1, pageBreakBefore: true, children: [new TextRun('Vista general')] }));
hijos.push(imagen(general, 560));
hijos.push(texto('La imagen está en alta resolución: en Word se puede ampliar para leer las tablas.', { r: { color: '61736B', italics: true }, p: { alignment: AlignmentType.CENTER } }));

for (const [ns, sub, , , desc] of BANDAS) {
  const tablas = DATA.tables.filter(t => t.ns === ns);
  hijos.push(new Paragraph({
    heading: HeadingLevel.HEADING_1, pageBreakBefore: true,
    children: [new TextRun({ text: ns, color: COLOR[ns], font: 'Consolas' }), new TextRun({ text: ` — ${sub}`, color: '61736B' })],
  }));
  hijos.push(texto(`${desc} (${tablas.length} tablas)`));
  hijos.push(imagen(porEsquema[ns], 440));
  hijos.push(new Paragraph({ spacing: { before: 240 }, children: [] }));
  hijos.push(new Table({
    width: { size: 100, type: WidthType.PERCENTAGE },
    columnWidths: [3600, 11500],
    rows: [
      new TableRow({ tableHeader: true, children: ['Tabla', 'Qué guarda'].map(t =>
        celda(new Paragraph({ children: [new TextRun({ text: t, bold: true })] }), { shading: fondo(aclarar(COLOR[ns])) })) }),
      ...tablas.map(t => new TableRow({ children: [
        celda(new Paragraph({ children: [new TextRun({ text: t.name, font: 'Consolas', bold: true })] })),
        celda(new Paragraph(t.note || '')),
      ] })),
    ],
  }));
}

const doc = new Document({
  creator: 'SERLOGIN ERP',
  title: 'Plano de la base de datos',
  styles: { default: { document: { run: { font: 'Calibri', size: 21 } } } },
  sections: [{
    properties: { page: { size: { orientation: PageOrientation.LANDSCAPE }, margin: { top: 850, bottom: 850, left: 850, right: 850 } } },
    children: hijos,
  }],
});

Packer.toBuffer(doc).then(buf => {
  fs.writeFileSync(path.join(DOCS, 'PLANO_BD.docx'), buf);
  fs.writeFileSync(path.join(DOCS, 'PLANO_BD.png'), general);
  fs.rmSync(TMP, { recursive: true, force: true });
  const g = tamPng(general);
  console.log(`docs/PLANO_BD.docx · ${(buf.length / 1024 / 1024).toFixed(1)} MB · vista general ${g.w}×${g.h} + ${BANDAS.length} esquemas`);
  console.log(`docs/PLANO_BD.png  · ${(general.length / 1024).toFixed(0)} kB`);
});

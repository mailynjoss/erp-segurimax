#!/usr/bin/env node
'use strict';
/* Genera docs/DDL_DETALLADO.html y docs/DDL_DETALLADO.pdf: el DDL de serlogin_erp
   tabla por tabla, para imprimir (A4 vertical, texto negro sobre blanco).

     node diagramas/ddl_detallado.js                    HTML y PDF del negocio (serlogin_erp)
     node diagramas/ddl_detallado.js --central          lo mismo de serlogin_central (DDL_DETALLADO_CENTRAL.*)
     node diagramas/ddl_detallado.js --sin-pdf          solo el HTML

   Todo sale del catálogo de la base que está corriendo (columnas, restricciones,
   índices, triggers, políticas RLS, vistas y el código de las funciones), no de
   ddl_completo.sql: lo que se imprime es lo que hay. notas.js aporta el porqué.
   Para el PDF usa Edge o Chrome sin ventana. Igual que generar.js, consulta el
   contenedor serlogin_db. */

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync, spawnSync } = require('child_process');
const { pathToFileURL } = require('url');

const AQUI = __dirname;
const DOCS = path.join(AQUI, '..', '..', 'docs');
const CONTENEDOR = process.env.SERLOGIN_DB_CONTAINER || 'serlogin_db';
const sinPdf = process.argv.includes('--sin-pdf');
const central = process.argv.includes('--central');

const LISTA_ERP = "'registry','comun','comercial','clientes','inventario','flota','incidentes'";
const CFG = central ? {
  base: 'serlogin_central', lista: "'central','oauth'", notas: './notas_central.js', ddl: path.join('central', 'ddl_central.sql'),
  nombre: 'DDL_DETALLADO_CENTRAL', titulo: 'DDL de SERLOGIN CENTRAL', corto: 'SERLOGIN CENTRAL',
  bullets: [
    'Esta base guarda la <b>identidad y los permisos</b> y es compartida por varios sistemas (ERP, GPS, panel de auditoría). No contiene lógica de negocio.',
    'El ERP no la consulta con claves foráneas: guarda una réplica mínima de organizaciones y usuarios en su esquema <code>registry</code>, con los mismos ids.',
    'Tiene dos esquemas: <b>central</b> (organizaciones, usuarios, credenciales, roles, permisos, sesiones y auditoría) y <b>oauth</b> (acceso de aplicaciones y renovación de sesión).',
    'Las contraseñas se guardan como hash y los tokens como huella: nunca en claro. La auditoría registra cada cambio sin incluir secretos.',
    'La organización de tipo <i>serlogin</i> es la plataforma y ve todas las demás; cada cooperativa solo ve lo suyo (RLS).',
  ],
  esquemas: [
    ['central', 'Organizaciones, usuarios, credenciales, módulos, acciones, permisos, roles, dispositivos, eventos de sesión y auditoría.'],
    ['oauth', 'Credenciales de aplicaciones cliente, tokens de renovación y tokens revocados.'],
  ],
} : {
  base: 'serlogin_erp', lista: LISTA_ERP, notas: './notas.js', ddl: path.join('erp', 'ddl_completo.sql'),
  nombre: 'DDL_DETALLADO', titulo: 'DDL de SERLOGIN ERP', corto: 'SERLOGIN ERP',
  bullets: [
    'Las claves foráneas «misma org.» son compuestas (org_id, id): la base impide relacionar datos de dos organizaciones distintas.',
    'Toda tabla tiene RLS activo: cada organización solo ve lo suyo; la organización de tipo <i>serlogin</i> ve todo.',
    'El kardex y el stock solo los escribe la base, a través de <code>inventario.movimiento</code>.',
    'La identidad (usuarios, roles, OAuth) vive en otra base, <b>serlogin_central</b>: aquí solo hay una réplica en <code>registry</code>.',
  ],
  esquemas: null,
};
const SALIDA = central ? path.join(DOCS, 'central') : DOCS;   // cada base en su carpeta; el negocio sigue en docs/
fs.mkdirSync(SALIDA, { recursive: true });
const SALIDA_HTML = path.join(SALIDA, CFG.nombre + '.html');
const SALIDA_PDF = path.join(SALIDA, CFG.nombre + '.pdf');

const sqlTexto = fs.readFileSync(path.join(AQUI, 'ddl_detallado.sql'), 'utf8').split(LISTA_ERP).join(CFG.lista);
const out = execFileSync('docker', ['exec', '-i', CONTENEDOR, 'psql', '-U', 'postgres', '-d', CFG.base],
  { input: sqlTexto, encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });
const D = JSON.parse(out.slice(out.indexOf('{')));
D.tablas = D.tablas || []; D.vistas = D.vistas || []; D.funciones = D.funciones || [];   // json_agg da null si no hay filas
const notas = require(CFG.notas);

const ddl = fs.readFileSync(path.join(AQUI, '..', CFG.ddl), 'utf8');
const version = (/Versión:\s*([\d.]+)/.exec(ddl) || [])[1] || '';

const ESQUEMAS = CFG.esquemas || [
  ['registry', 'Réplica mínima de la base central: organizaciones y usuarios con los mismos ids.'],
  ['comun', 'Piezas compartidas: archivos, notificaciones, auditoría, numeración, parámetros, informes y cierre de mes.'],
  ['comercial', 'Lo que SERLOGIN cobra a cada cooperativa: planes, suscripciones, facturas y pagos.'],
  ['clientes', 'Clientes finales, contratos y comprobantes electrónicos del SRI.'],
  ['inventario', 'Bodegas, productos, stock, kardex, compras, movimientos, conteos y órdenes de trabajo.'],
  ['flota', 'Vehículos, conductores, GPS (Traccar), viajes, combustible, mantenimiento, odómetro y novedades.'],
  ['incidentes', 'Robos, choques, averías y SOS, con su parte policial, ECU 911 y siniestro.'],
];

const esc = s => String(s == null ? '' : s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
const corto = t => t.replace('timestamp with time zone', 'timestamptz').replace('character varying', 'varchar')
  .replace('double precision', 'float8').replace(/^numeric\((\d+),(\d+)\)$/, 'numeric($1,$2)');
const listaCols = s => s.split(',').map(x => x.trim());

function analizar(t) {
  const pk = new Set(), uq = new Set(), fk = new Map();
  const marca = (m, c, v) => { if (!m.has(c)) m.set(c, []); m.get(c).push(v); };
  for (const k of t.cons || []) {
    if (k.tipo === 'p') { for (const c of listaCols(/\((.*?)\)/.exec(k.def)[1])) pk.add(c); }
    else if (k.tipo === 'u') {
      const cs = listaCols(/\((.*?)\)/.exec(k.def)[1]);
      if (cs.length === 1) uq.add(cs[0]);
    } else if (k.tipo === 'f') {
      const f = /FOREIGN KEY \((.+?)\) REFERENCES (\S+?)\((.+?)\)(.*)$/.exec(k.def);
      if (!f) continue;
      const cs = listaCols(f[1]), padre = f[2], pc = listaCols(f[3]), resto = f[4].trim();
      const extra = /ON DELETE CASCADE/.test(resto) ? ' · borra en cascada' : '';
      if (cs.length === 2 && cs[0] === 'org_id') marca(fk, cs[1], `→ ${padre}(${pc[1]}) · misma org.${extra}`);
      else if (cs.length === 1) marca(fk, cs[0], `→ ${padre}(${pc[0]})${extra}`);
      else cs.forEach((c, i) => marca(fk, c, `→ ${padre}(${pc[i]})${extra}`));
    }
  }
  return { pk, uq, fk };
}

function defecto(c) {
  if (c.gen === 's') return `GENERADA: ${c.def}`;
  if (c.ident) return 'IDENTITY';
  if (!c.def) return '';
  if (/^nextval\(/.test(c.def)) return 'autonumérico';
  return c.def.replace(/::[a-z ]+(\[\])?/g, '').replace(/^\((.*)\)$/, '$1');
}

function indice(i) {
  let d = i.def.replace(/^CREATE (UNIQUE )?INDEX \S+ ON \S+ USING (\w+) /, (m, u, met) => `${u ? 'ÚNICO ' : ''}${met} `);
  return d;
}

function disparador(g) {
  const m = /^CREATE (?:CONSTRAINT )?TRIGGER (\S+) (BEFORE|AFTER|INSTEAD OF) (.+?) ON \S+ (?:.*?)FOR EACH (ROW|STATEMENT)(?: WHEN \((.*)\))? EXECUTE FUNCTION (.+)$/s.exec(g.def);
  if (!m) return { cuando: '', evento: '', fn: g.def };
  return { cuando: m[2], evento: m[3], fila: m[4] === 'ROW' ? 'por fila' : 'por sentencia', cond: m[5] || '', fn: m[6] };
}

const porEsquema = {};
for (const t of D.tablas) (porEsquema[t.ns] = porEsquema[t.ns] || []).push(t);
const ancla = (ns, n) => `t-${ns}-${n}`;

// ── portada e índice ──
let h = '';
const nTablas = D.tablas.length;
const sum = a => a.reduce((x, y) => x + y, 0);
const nCols = sum(D.tablas.map(t => (t.cols || []).length));
const nTrg = sum(D.tablas.map(t => (t.trg || []).length));
const nIdx = sum(D.tablas.map(t => (t.idx || []).length));
const nPol = sum(D.tablas.map(t => (t.pol || []).length));
const nCons = sum(D.tablas.map(t => (t.cons || []).length));

h += `<section class="portada">
<h1>${CFG.titulo}</h1>
<p class="sub">Base ${CFG.base} · versión ${esc(version)} · generado ${esc(D.generado)} desde la base en funcionamiento</p>
<div class="cifras">
 <div><b>${nTablas}</b><span>tablas</span></div><div><b>${nCols}</b><span>columnas</span></div>
 <div><b>${nCons}</b><span>restricciones</span></div><div><b>${nIdx}</b><span>índices</span></div>
 <div><b>${nTrg}</b><span>triggers</span></div><div><b>${nPol}</b><span>políticas RLS</span></div>
 <div><b>${D.vistas.length}</b><span>vistas</span></div><div><b>${D.funciones.length}</b><span>funciones</span></div>
</div>
<h2>Cómo leer este documento</h2>
<ul>
<li>Cada tabla muestra: qué guarda, sus columnas (tipo, si admite nulos, relación, valor por defecto), restricciones, índices, triggers y políticas de seguridad por fila (RLS).</li>
<li><b>PK</b> clave primaria · <b>FK</b> clave foránea (con la tabla a la que apunta) · <b>U</b> valor único.</li>
${CFG.bullets.map(b => `<li>${b}</li>`).join('\n')}
<li>Al final: ${D.vistas.length ? 'las vistas con su consulta y ' : ''}las funciones con su código.</li>
</ul>
<h2>Índice</h2>
${ESQUEMAS.map(([ns, desc]) => `<div class="ind"><h3><a href="#esq-${ns}">${ns}</a> <small>${(porEsquema[ns] || []).length} tablas</small></h3><p>${esc(desc)}</p><p class="tl">${
  (porEsquema[ns] || []).map(t => `<a href="#${ancla(ns, t.name)}">${t.name}</a>`).join(' · ')}</p></div>`).join('')}
<p class="tl">${D.vistas.length ? '<a href="#vistas">Vistas</a> · ' : ''}<a href="#funciones">Funciones</a></p>
</section>`;

// ── tablas ──
for (const [ns, desc] of ESQUEMAS) {
  h += `<section class="esq" id="esq-${ns}"><h2 class="esqh">${ns}</h2><p class="esqd">${esc(desc)}</p>`;
  for (const t of porEsquema[ns] || []) {
    const k = `${ns}.${t.name}`, nota = notas[k] || {};
    const { pk, uq, fk } = analizar(t);
    h += `<article class="tabla" id="${ancla(ns, t.name)}">
<h3><span class="ns">${ns}.</span>${t.name}<em>${t.cols.length} columnas · ${(t.cons || []).length} restricciones · ${(t.idx || []).length} índices · ${(t.trg || []).length} triggers${t.rls ? ' · RLS' : ''}</em></h3>
${nota.note ? `<p class="nota">${esc(nota.note)}</p>` : ''}
<table class="cols"><thead><tr><th>Columna</th><th>Tipo</th><th>Nulo</th><th>Clave / relación</th><th>Por defecto</th><th>Para qué sirve</th></tr></thead><tbody>`;
    for (const c of t.cols) {
      const marcas = [];
      if (pk.has(c.n)) marcas.push('<b>PK</b>');
      if (uq.has(c.n)) marcas.push('<b>U</b>');
      for (const f of fk.get(c.n) || []) marcas.push(`<b>FK</b> ${esc(f)}`);
      h += `<tr><td class="mono${pk.has(c.n) ? ' pkc' : ''}">${esc(c.n)}</td><td class="mono">${esc(corto(c.t))}</td><td>${c.nn ? 'no' : 'sí'}</td><td class="mono rel">${marcas.join('<br>')}</td><td class="mono def">${esc(defecto(c))}</td><td>${esc((nota.cols || {})[c.n] || '')}</td></tr>`;
    }
    h += '</tbody></table>';

    const cons = (t.cons || []).filter(x => x.tipo !== 'f' || true);
    if (cons.length) {
      const nombre = { p: 'Clave primaria', u: 'Único', f: 'Clave foránea', c: 'Valida', x: 'Exclusión' };
      h += '<h4>Restricciones</h4><table class="sub t-cons"><thead><tr><th>Nombre</th><th>Tipo</th><th>Definición</th></tr></thead><tbody>';
      for (const x of cons) h += `<tr><td class="mono">${esc(x.n)}</td><td>${nombre[x.tipo] || x.tipo}</td><td class="mono">${esc(x.def)}</td></tr>`;
      h += '</tbody></table>';
    }
    if ((t.idx || []).length) {
      h += '<h4>Índices</h4><table class="sub t-idx"><thead><tr><th>Nombre</th><th>Definición</th></tr></thead><tbody>';
      for (const i of t.idx) h += `<tr><td class="mono">${esc(i.n)}</td><td class="mono">${esc(indice(i))}</td></tr>`;
      h += '</tbody></table>';
    }
    if ((t.trg || []).length) {
      h += '<h4>Triggers</h4><table class="sub t-trg"><thead><tr><th>Nombre</th><th>Cuándo</th><th>Eventos</th><th>Ejecuta</th></tr></thead><tbody>';
      for (const g of t.trg) {
        const d = disparador(g);
        h += `<tr><td class="mono">${esc(g.n)}</td><td>${esc(d.cuando)} ${esc(d.fila || '')}</td><td class="mono">${esc(d.evento)}${d.cond ? '<br>cuando ' + esc(d.cond) : ''}</td><td class="mono">${esc(d.fn)}</td></tr>`;
      }
      h += '</tbody></table>';
    }
    if ((t.pol || []).length) {
      h += '<h4>Seguridad por fila (RLS)</h4><table class="sub t-pol"><thead><tr><th>Política</th><th>Aplica a</th><th>Condición</th></tr></thead><tbody>';
      for (const p of t.pol) {
        h += `<tr><td class="mono">${esc(p.n)}</td><td>${esc(p.cmd)}</td><td class="mono">${p.using ? 'ver/usar: ' + esc(p.using) : ''}${p.check ? '<br>escribir: ' + esc(p.check) : ''}</td></tr>`;
      }
      h += '</tbody></table>';
    }
    h += '</article>';
  }
  h += '</section>';
}

// ── vistas ──
if (D.vistas.length) {
  h += '<section class="esq" id="vistas"><h2 class="esqh">Vistas</h2><p class="esqd">Todas con security_invoker: respetan el RLS de quien consulta.</p>';
  for (const v of D.vistas) {
    h += `<article class="tabla"><h3><span class="ns">${v.ns}.</span>${v.name}<em>${esc(v.opts)}</em></h3><pre>${esc(v.def.trim())}</pre></article>`;
  }
  h += '</section>';
}

// ── funciones ──
const vol = { i: 'inmutable', s: 'estable', v: 'volátil' };
h += '<section class="esq" id="funciones"><h2 class="esqh">Funciones</h2><p class="esqd">Con su código. Las trg_* son funciones de triggers.</p>';
for (const f of D.funciones) {
  const usada = (f.usada_por || []).length ? `<p class="nota">Se ejecuta desde triggers de: ${esc(f.usada_por.join(', '))}</p>` : '';
  h += `<article class="tabla"><h3><span class="ns">${f.ns}.</span>${esc(f.name)}(${esc(f.args)})<em>→ ${esc(f.ret)} · ${esc(f.lang)} · ${vol[f.vol] || f.vol}${f.secdef ? ' · SECURITY DEFINER' : ''}</em></h3>${usada}<pre>${esc(f.src.trim())}</pre></article>`;
}
h += '</section>';

const html = `<!doctype html>
<html lang="es"><head><meta charset="utf-8"><title>${CFG.titulo}</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Archivo:wght@400;600;700&family=IBM+Plex+Mono:wght@400;500;600&display=swap">
<style>
@page{size:A4;margin:13mm 11mm 14mm 11mm;@bottom-center{content:"${CFG.corto} · DDL · página " counter(page) " de " counter(pages);font:8pt "IBM Plex Mono",monospace;color:#000}}
*{box-sizing:border-box}
body{margin:0;background:#fff;color:#000;font:9pt/1.4 Archivo,"Segoe UI",sans-serif;-webkit-print-color-adjust:exact;print-color-adjust:exact}
a{color:#000;text-decoration:none}
.mono,code,pre{font-family:"IBM Plex Mono",Consolas,monospace}
h1{font:700 26pt/1.1 Archivo,sans-serif;margin:0 0 3mm}
.sub{font:500 9.5pt "IBM Plex Mono",monospace;color:#222;margin:0 0 8mm}
h2{font:700 13pt Archivo,sans-serif;margin:7mm 0 2mm;border-bottom:1.5pt solid #000;padding-bottom:1mm}
.cifras{display:grid;grid-template-columns:repeat(8,1fr);gap:3mm;margin:0 0 4mm}
.cifras div{border:1pt solid #000;padding:2mm 1mm;text-align:center}
.cifras b{display:block;font:700 15pt Archivo,sans-serif}
.cifras span{font-size:7pt}
.portada ul{margin:0 0 0 4mm;padding:0}.portada li{margin:1mm 0}
.ind{margin:0 0 2.2mm;break-inside:avoid}
.ind h3{font:700 10.5pt "IBM Plex Mono",monospace;margin:0}.ind h3 small{font:500 8pt Archivo,sans-serif;color:#222}
.ind p{margin:0}.tl{font:7.8pt/1.5 "IBM Plex Mono",monospace;color:#111}
.esq{break-before:page}
.esqh{font:700 22pt "IBM Plex Mono",monospace;border:0;margin:0;padding:0;letter-spacing:.04em}
.esqd{margin:1mm 0 5mm;color:#222}
.tabla{margin:0 0 7mm}
.tabla h3{font:700 11pt "IBM Plex Mono",monospace;margin:0;padding:1.6mm 2.4mm;background:#d4d4d4;border:1.2pt solid #000;border-bottom:0;break-after:avoid;display:flex;align-items:baseline;gap:3mm;flex-wrap:wrap}
.tabla h3 .ns{font-weight:400;color:#222}
.tabla h3 em{margin-left:auto;font:500 7pt "IBM Plex Mono",monospace;font-style:normal;color:#111}
.tabla h4{font:700 8.5pt Archivo,sans-serif;margin:3mm 0 1mm;break-after:avoid}
.nota{margin:0;padding:1.6mm 2.4mm;border:1.2pt solid #000;border-bottom:0;border-top:0;font-size:8.6pt}
table{border-collapse:collapse;width:100%;table-layout:fixed}
th,td{border:.6pt solid #000;padding:.9mm 1.4mm;vertical-align:top;text-align:left;word-break:break-word;overflow-wrap:anywhere}
th{background:#e4e4e4;font:700 7pt Archivo,sans-serif;text-transform:uppercase;letter-spacing:.03em}
tr{break-inside:avoid}
table.cols{border:1.2pt solid #000;font-size:7.8pt}
table.cols td.mono,table.cols td.rel,table.cols td.def{font-size:7.2pt}
table.cols th:nth-child(1){width:33mm}table.cols th:nth-child(2){width:22mm}table.cols th:nth-child(3){width:11.5mm}
table.cols th:nth-child(4){width:48mm}table.cols th:nth-child(5){width:25mm}
td.pkc{font-weight:700}
table.sub{font-size:7.6pt}table.sub td.mono{font-size:7pt}
table.sub th:nth-child(1){width:46mm}
.t-cons th:nth-child(2){width:24mm}.t-trg th:nth-child(2){width:27mm}.t-trg th:nth-child(3){width:46mm}.t-pol th:nth-child(2){width:20mm}
pre{margin:0;padding:2mm 2.4mm;border:1.2pt solid #000;background:#fff;font-size:7pt;line-height:1.35;white-space:pre-wrap;overflow-wrap:anywhere}
.tabla h3+pre{border-top:0}
.tabla .nota+pre{border-top:1.2pt solid #000}
</style></head>
<body>
${h}
</body></html>`;
fs.writeFileSync(SALIDA_HTML, html);
console.log(`${path.relative(path.join(DOCS, '..'), SALIDA_HTML).split(path.sep).join('/')} · ${nTablas} tablas, ${D.vistas.length} vistas, ${D.funciones.length} funciones · ${(html.length / 1024).toFixed(0)} kB`);

// ── PDF ──
function buscarNavegador() {
  return ['C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe', 'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe', '/usr/bin/microsoft-edge', '/usr/bin/google-chrome', '/usr/bin/chromium']
    .find(p => fs.existsSync(p));
}
function destinoPdf() {
  if (!fs.existsSync(SALIDA_PDF)) return SALIDA_PDF;
  try { fs.closeSync(fs.openSync(SALIDA_PDF, 'r+')); fs.unlinkSync(SALIDA_PDF); return SALIDA_PDF; }
  catch (e) { return SALIDA_PDF.replace(/\.pdf$/, `_${new Date().toTimeString().slice(0, 5).replace(':', '')}.pdf`); }
}
if (!sinPdf) {
  const nav = buscarNavegador();
  if (!nav) { console.error('No encontré Edge ni Chrome: el HTML quedó listo, imprímelo desde el navegador.'); process.exit(0); }
  const pdf = destinoPdf();
  const perfil = fs.mkdtempSync(path.join(os.tmpdir(), 'ddl-'));
  const r = spawnSync(nav, ['--headless=new', '--disable-gpu', '--no-first-run', `--user-data-dir=${perfil}`, '--virtual-time-budget=8000',
    '--no-pdf-header-footer', `--print-to-pdf=${pdf}`, pathToFileURL(SALIDA_HTML).href], { timeout: 240000 });
  try { fs.rmSync(perfil, { recursive: true, force: true }); } catch (e) { /* queda en %TEMP% */ }
  if (r.error || !fs.existsSync(pdf)) { console.error('El navegador no escribió el PDF.'); process.exit(1); }
  const t = fs.readFileSync(pdf).toString('latin1');
  console.log(`${path.relative(path.join(DOCS, '..'), pdf).split(path.sep).join('/')} · ${(t.match(/\/Type\s*\/Page[^s]/g) || []).length} páginas · ${(fs.statSync(pdf).size / 1024).toFixed(0)} kB`);
}

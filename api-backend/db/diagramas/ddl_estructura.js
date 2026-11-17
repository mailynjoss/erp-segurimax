#!/usr/bin/env node
'use strict';
/* Genera docs/central/DDL_ESTRUCTURA_CENTRAL.sql: SOLO la estructura de serlogin_central, para revisarla
   de corrido. Tablas, columnas, claves primarias y foráneas, únicos, restricciones CHECK e índices, cada tabla y
   columna con la nota que explica para qué sirve. Sin datos, sin triggers, sin vistas, sin seguridad por fila y sin
   las funciones del negocio: eso está en db/central/ddl_central.sql y rls_central.sql.

     node db/diagramas/ddl_estructura.js        (lee el catálogo de la base serlogin_central del contenedor)

   El archivo se puede cargar solo en una base vacía. Lleva las funciones pequeñas que usan un DEFAULT o un CHECK (se detectan
   solas), para que cargue sin depender de nada más. */

const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const CONTENEDOR = process.env.SERLOGIN_DB_CONTAINER || 'serlogin_db';
const SALIDA = path.join(__dirname, '..', '..', '..', 'docs', 'central', 'DDL_ESTRUCTURA_CENTRAL.sql');
const notas = require('./notas_central.js');

const SQL = `
\\pset format unaligned
\\pset tuples_only on
SELECT json_build_object(
 'tablas', (SELECT json_agg(t ORDER BY t.esquema, t.nombre) FROM (
    SELECT n.nspname AS esquema, c.relname AS nombre,
      (SELECT json_agg(json_build_object('n', a.attname, 'tipo', format_type(a.atttypid, a.atttypmod), 'nn', a.attnotnull,
                                         'def', pg_get_expr(d.adbin, d.adrelid), 'gen', a.attgenerated) ORDER BY a.attnum)
         FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
        WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped) AS cols,
      (SELECT json_agg(json_build_object('n', co.conname, 'tipo', co.contype, 'def', pg_get_constraintdef(co.oid))
                       ORDER BY CASE co.contype WHEN 'p' THEN 1 WHEN 'u' THEN 2 WHEN 'c' THEN 3 ELSE 4 END, co.conname)
         FROM pg_constraint co WHERE co.conrelid = c.oid) AS cons,
      (SELECT json_agg(pg_get_indexdef(i.indexrelid) ORDER BY i.indexrelid::regclass::text)
         FROM pg_index i WHERE i.indrelid = c.oid AND NOT i.indisprimary
          AND NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conindid = i.indexrelid)) AS idx
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE c.relkind = 'r' AND n.nspname IN ('central', 'oauth')) t),
 'funciones', (SELECT json_agg(pg_get_functiondef(p.oid) ORDER BY n.nspname, p.proname)
                 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                WHERE n.nspname IN ('central', 'oauth', 'app') AND p.prokind = 'f' AND p.prorettype <> 'trigger'::regtype
                  AND (EXISTS (SELECT 1 FROM pg_attrdef d JOIN pg_class c ON c.oid = d.adrelid
                                WHERE c.relnamespace IN ('central'::regnamespace, 'oauth'::regnamespace) AND pg_get_expr(d.adbin, d.adrelid) LIKE '%' || n.nspname || '.' || p.proname || '(%')
                    OR EXISTS (SELECT 1 FROM pg_constraint k WHERE k.contype = 'c' AND k.connamespace IN ('central'::regnamespace, 'oauth'::regnamespace)
                                AND pg_get_constraintdef(k.oid) LIKE '%' || n.nspname || '.' || p.proname || '(%')))
);
`;

const crudo = execFileSync('docker', ['exec', '-i', CONTENEDOR, 'psql', '-U', 'postgres', '-d', 'serlogin_central'],
  { input: SQL, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
const data = JSON.parse(crudo.slice(crudo.indexOf('{')));

/* comentario SQL de varias líneas, a un ancho razonable */
function comentario(texto, sangria) {
  const ancho = 118 - sangria.length - 3;
  const lineas = [];
  let l = '';
  for (const p of String(texto).split(/\s+/)) {
    if (l && (l + ' ' + p).length > ancho) { lineas.push(l); l = p; } else { l = l ? l + ' ' + p : p; }
  }
  if (l) lineas.push(l);
  return lineas.map(x => `${sangria}-- ${x}`).join('\n') + '\n';
}

function columna(c) {
  let tipo = c.tipo.toUpperCase().replace('TIMESTAMP WITH TIME ZONE', 'TIMESTAMPTZ').replace('CHARACTER VARYING', 'VARCHAR');
  let extra = '';
  if (c.gen === 's') return `${c.n} ${tipo} GENERATED ALWAYS AS ${c.def} STORED`;
  if (c.def && /^nextval\(/.test(c.def) && /^BIGINT$/.test(tipo)) tipo = 'BIGSERIAL';
  else if (c.def) extra += ` DEFAULT ${c.def}`;
  if (c.nn && tipo !== 'BIGSERIAL') extra = ' NOT NULL' + extra;
  else if (c.nn) extra = '';
  return `${c.n} ${tipo}${extra}`;
}

const sal = [];
sal.push(`-- =====================================================================
-- SERLOGIN — Base CENTRAL (serlogin_central): SOLO LA ESTRUCTURA
-- Generado del catálogo de la base el ${new Date().toISOString().slice(0, 10)}. No lo edites a mano: se regenera con
--   node db/diagramas/ddl_estructura.js
--
-- Qué trae: tablas, columnas, claves primarias, únicos, restricciones CHECK, claves foráneas e índices, cada tabla y cada
-- columna con su nota. Qué NO trae: datos, triggers, vistas, seguridad por fila (RLS), permisos del rol de la API ni las
-- funciones del negocio. Eso está completo en db/central/ddl_central.sql y db/central/rls_central.sql.
-- Para cargarlo solo en una base vacía; lleva las funciones pequeñas que usan un DEFAULT o un CHECK.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS citext;

CREATE SCHEMA IF NOT EXISTS central;
CREATE SCHEMA IF NOT EXISTS oauth;
CREATE SCHEMA IF NOT EXISTS app;
`);

for (const f of data.funciones) sal.push('\n' + f.trim() + ';\n');

const fks = [];
let esquemaActual = '';
for (const t of data.tablas) {
  const clave = `${t.esquema}.${t.nombre}`;
  const nota = notas[clave] || {};
  if (t.esquema !== esquemaActual) {
    esquemaActual = t.esquema;
    sal.push(`\n-- ${'═'.repeat(3)} esquema ${t.esquema} ${'═'.repeat(60)}\n`);
  }
  sal.push('\n' + (nota.note ? comentario(nota.note, '') : ''));
  const lineas = [];
  for (const c of t.cols) {
    const n = (nota.cols || {})[c.n];
    lineas.push({ txt: columna(c), nota: n });
  }
  for (const k of t.cons || []) {
    if (k.tipo === 'f') { fks.push(`ALTER TABLE ${clave}\n    ADD CONSTRAINT ${k.n} ${k.def};`); continue; }
    lineas.push({ txt: `CONSTRAINT ${k.n} ${k.def}` });
  }
  let cuerpo = '';
  lineas.forEach((l, i) => {
    if (l.nota) cuerpo += comentario(l.nota, '    ');
    cuerpo += `    ${l.txt}${i < lineas.length - 1 ? ',' : ''}\n`;
  });
  sal.push(`CREATE TABLE ${clave} (\n${cuerpo});\n`);
  for (const ix of t.idx || []) sal.push(ix.replace(/ USING btree/, '') + ';\n');
}

sal.push(`\n-- ${'═'.repeat(3)} claves foráneas (después de crear todas las tablas) ${'═'.repeat(30)}\n`);
sal.push(fks.join('\n\n') + '\n');

fs.mkdirSync(path.dirname(SALIDA), { recursive: true });
fs.writeFileSync(SALIDA, sal.join(''), 'utf8');
console.log(`${path.relative(path.join(__dirname, '..', '..', '..'), SALIDA).split(path.sep).join('/')} · ${data.tablas.length} tablas · ${fks.length} claves foráneas · ${(sal.join('').length / 1024).toFixed(0)} kB`);

#!/usr/bin/env node
'use strict';
/* Migraciones de la base CENTRAL (serlogin_central): archivos numerados, cada uno con su reversa.

     node db/central/migrar.js estado                    qué está aplicada, pendiente o modificada
     node db/central/migrar.js subir [--hasta 2]         aplica las pendientes, en orden (una transacción cada una)
     node db/central/migrar.js revertir [--cantidad 1]   deshace las últimas, con su archivo U
     node db/central/migrar.js revertir --incluir-base   permite deshacer también V001 (borra todo CENTRAL)

   Los archivos están en db/central/migraciones/:  V002__nombre.sql (el cambio) y U002__nombre.sql (su reversa).
   Reglas: un archivo aplicado no se edita (se guarda su huella y, si cambia, se detiene todo); toda V tiene su U;
   los números son seguidos desde 1. ddl_central.sql y rls_central.sql siguen siendo la referencia del estado final.

   Conexión: CENTRAL_ADMIN_URL (usuario con permiso para crear esquemas), o la de DATABASE_ADMIN_URL cambiando la base
   por serlogin_central. No usa la de la API (central_api no puede crear nada). --dir usa otra carpeta (pruebas). */

require('dotenv').config();
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { Client } = require('pg');

const args = process.argv.slice(2);
const orden = args[0] && !args[0].startsWith('--') ? args[0] : 'estado';
const opcion = nombre => {
  const i = args.indexOf('--' + nombre);
  if (i === -1) return null;
  return args[i + 1] && !args[i + 1].startsWith('--') ? args[i + 1] : true;
};
const DIR = path.resolve(opcion('dir') || path.join(__dirname, 'migraciones'));
const CLAVE_BLOQUEO = 7340001;   // evita que dos personas migren a la vez

function urlConexion() {
  if (process.env.CENTRAL_ADMIN_URL) return process.env.CENTRAL_ADMIN_URL;
  if (process.env.DATABASE_ADMIN_URL) {
    const u = new URL(process.env.DATABASE_ADMIN_URL);
    u.pathname = '/serlogin_central';
    return u.toString();
  }
  throw new Error('Falta CENTRAL_ADMIN_URL (o DATABASE_ADMIN_URL) en el entorno.');
}

const huella = texto => crypto.createHash('sha256').update(texto.replace(/\r\n/g, '\n')).digest('hex');

function leerArchivos() {
  const v = new Map(), u = new Map();
  for (const f of fs.readdirSync(DIR).filter(x => x.endsWith('.sql')).sort()) {
    const m = /^([VU])(\d{3,})__([a-z0-9_]+)\.sql$/.exec(f);
    if (!m) throw new Error(`El archivo ${f} no sigue el nombre V000__nombre.sql / U000__nombre.sql`);
    const numero = Number(m[2]);
    const destino = m[1] === 'V' ? v : u;
    if (destino.has(numero)) throw new Error(`Hay dos archivos ${m[1]}${m[2]}`);
    const sql = fs.readFileSync(path.join(DIR, f), 'utf8').replace(/^﻿/, '');   // sin BOM de editor
    destino.set(numero, { numero, nombre: m[3], archivo: f, sql, huella: huella(sql) });
  }
  const numeros = [...v.keys()].sort((a, b) => a - b);
  numeros.forEach((n, i) => { if (n !== i + 1) throw new Error(`Los números de migración deben ser seguidos desde 1: falta V${String(i + 1).padStart(3, '0')}`); });
  for (const n of numeros) {
    if (!u.has(n)) throw new Error(`V${String(n).padStart(3, '0')} no tiene su reversa U${String(n).padStart(3, '0')}__${v.get(n).nombre}.sql`);
    if (u.get(n).nombre !== v.get(n).nombre) throw new Error(`V${String(n).padStart(3, '0')} y su reversa no se llaman igual`);
  }
  for (const n of u.keys()) if (!v.has(n)) throw new Error(`La reversa U${String(n).padStart(3, '0')} no tiene su migración V`);
  return { v, u, numeros };
}

async function aplicadas(c) {
  await c.query(`CREATE TABLE IF NOT EXISTS public.central_migracion (
      version     INT PRIMARY KEY,
      nombre      TEXT NOT NULL,
      huella      TEXT NOT NULL,
      aplicada_en TIMESTAMPTZ NOT NULL DEFAULT now())`);
  return new Map((await c.query('SELECT version, nombre, huella, aplicada_en FROM public.central_migracion ORDER BY version')).rows.map(r => [r.version, r]));
}

function verificar(archivos, hechas) {
  for (const [n, fila] of hechas) {
    const a = archivos.v.get(n);
    if (!a) throw new Error(`La migración V${String(n).padStart(3, '0')} está aplicada pero su archivo ya no existe.`);
    if (a.huella !== fila.huella) throw new Error(`${a.archivo} ya estaba aplicada y fue modificada. Un archivo aplicado no se edita: crea una migración nueva.`);
  }
}

async function ejecutar(c, sql, despues) {
  await c.query('BEGIN');
  try {
    await c.query(sql);
    await despues();
    await c.query('COMMIT');
  } catch (err) {
    await c.query('ROLLBACK');
    throw err;
  }
}

async function main() {
  if (!['estado', 'subir', 'revertir'].includes(orden)) throw new Error(`Orden desconocida: ${orden} (usa estado, subir o revertir)`);
  const archivos = leerArchivos();
  const c = new Client({ connectionString: urlConexion() });
  await c.connect();
  try {
    await c.query('SELECT pg_advisory_lock($1)', [CLAVE_BLOQUEO]);
    const hechas = await aplicadas(c);

    if (orden === 'estado') {
      for (const n of archivos.numeros) {
        const a = archivos.v.get(n), fila = hechas.get(n);
        const estado = !fila ? 'pendiente' : fila.huella !== a.huella ? 'MODIFICADA' : `aplicada ${fila.aplicada_en.toISOString().slice(0, 16).replace('T', ' ')}`;
        console.log(`V${String(n).padStart(3, '0')}  ${a.nombre.padEnd(32)} ${estado}`);
      }
      for (const n of hechas.keys()) if (!archivos.v.has(n)) console.log(`V${String(n).padStart(3, '0')}  (sin archivo)  aplicada`);
      return;
    }

    verificar(archivos, hechas);

    if (orden === 'subir') {
      const hasta = opcion('hasta') ? Number(opcion('hasta')) : Infinity;
      const pendientes = archivos.numeros.filter(n => !hechas.has(n) && n <= hasta);
      if (!pendientes.length) { console.log('Nada que aplicar: la base está al día.'); return; }
      for (const n of pendientes) {
        const a = archivos.v.get(n);
        console.log(`[subiendo] ${a.archivo} ...`);
        await ejecutar(c, a.sql, () => c.query('INSERT INTO public.central_migracion (version, nombre, huella) VALUES ($1, $2, $3)', [n, a.nombre, a.huella]));
        console.log(`[listo]    ${a.archivo}`);
      }
      return;
    }

    // revertir
    const cantidad = opcion('cantidad') ? Number(opcion('cantidad')) : 1;
    const ultimas = [...hechas.keys()].sort((a, b) => b - a).slice(0, cantidad);
    if (!ultimas.length) { console.log('No hay migraciones aplicadas.'); return; }
    if (ultimas.includes(1) && !opcion('incluir-base')) {
      throw new Error('Deshacer V001 borra todos los datos de CENTRAL. Si es lo que quieres, repite con --incluir-base.');
    }
    for (const n of ultimas) {
      const r = archivos.u.get(n);
      console.log(`[revirtiendo] ${r.archivo} ...`);
      await ejecutar(c, r.sql, () => c.query('DELETE FROM public.central_migracion WHERE version = $1', [n]));
      console.log(`[listo]       ${r.archivo}`);
    }
  } finally {
    await c.query('SELECT pg_advisory_unlock($1)', [CLAVE_BLOQUEO]).catch(() => {});
    await c.end();
  }
}

main().catch(err => {
  console.error('Migración fallida:', err.message);
  process.exit(1);
});

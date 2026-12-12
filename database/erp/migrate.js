'use strict';
require('dotenv').config();
const { Pool } = require('pg');
const fs   = require('fs');
const path = require('path');

const pool = new Pool({ connectionString: process.env.DATABASE_URL });

async function migrate() {
  const client = await pool.connect();
  try {
    await client.query(`
      CREATE TABLE IF NOT EXISTS public.migration_log (
        id         SERIAL PRIMARY KEY,
        filename   TEXT NOT NULL UNIQUE,
        applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
      )
    `);

    const { rows } = await client.query(
      'SELECT filename FROM public.migration_log ORDER BY filename'
    );
    const applied = new Set(rows.map(r => r.filename));

    const dir   = path.join(__dirname, 'migrations');
    const files = fs.readdirSync(dir).filter(f => f.endsWith('.sql')).sort();

    for (const file of files) {
      if (applied.has(file)) {
        console.log(`[skip]    ${file}`);
        continue;
      }
      const sql = fs.readFileSync(path.join(dir, file), 'utf8');
      console.log(`[running] ${file} ...`);
      await client.query('BEGIN');
      try {
        await client.query(sql);
        await client.query(
          'INSERT INTO public.migration_log (filename) VALUES ($1)',
          [file]
        );
        await client.query('COMMIT');
        console.log(`[done]    ${file}`);
      } catch (err) {
        await client.query('ROLLBACK');
        console.error(`[ERROR]   ${file}:`, err.message);
        throw err;
      }
    }
    console.log('\nMigraciones completadas.');
  } finally {
    client.release();
    await pool.end();
  }
}

migrate().catch(err => {
  console.error('Migración fallida:', err.message);
  process.exit(1);
});

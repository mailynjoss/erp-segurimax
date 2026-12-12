'use strict';
require('dotenv').config();
const { Pool } = require('pg');
const fs   = require('fs');
const path = require('path');

const pool = new Pool({ connectionString: process.env.DATABASE_URL });

async function seed() {
  const client = await pool.connect();
  const dir    = path.join(__dirname, 'seeds');
  const files  = fs.readdirSync(dir).filter(f => f.endsWith('.sql')).sort();

  try {
    for (const file of files) {
      const sql = fs.readFileSync(path.join(dir, file), 'utf8');
      console.log(`[seeding] ${file} ...`);
      await client.query('BEGIN');
      try {
        await client.query(sql);
        await client.query('COMMIT');
        console.log(`[done]    ${file}`);
      } catch (err) {
        await client.query('ROLLBACK');
        console.error(`[ERROR]   ${file}:`, err.message);
        throw err;
      }
    }
    console.log('\nSeed completado.');
  } finally {
    client.release();
    await pool.end();
  }
}

seed().catch(err => {
  console.error('Seed fallido:', err.message);
  process.exit(1);
});

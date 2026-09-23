'use strict';

const bcrypt  = require('bcryptjs');
const jwt     = require('jsonwebtoken');
const crypto  = require('crypto');
const pool    = require('../config/db');
const env     = require('../config/env');
const { UnauthorizedError, AppError } = require('../shared/errors');

// cliente_id interno del frontend (insertado en 008_oauth_web_client.sql)
const WEB_CLIENT_ID = 'serlogin-web';

// ── helpers ────────────────────────────────────────────────────────────────

function signAccess(payload) {
  return jwt.sign(payload, env.jwtSecret, { expiresIn: env.jwtExpiresIn });
}

function buildPayload(u, roles, permisos) {
  return {
    sub:    u.usuario_id,
    email:  u.email,
    nombre: u.nombre,   // alias calculado en el SELECT
    org_id: u.org_id,
    roles,
    permisos,
  };
}

/** Carga roles y permisos activos del usuario para su org */
async function cargarRolesYPermisos(client, usuario_id, org_id) {
  const { rows } = await client.query(
    `SELECT DISTINCT
        r.codigo AS rol,
        p.codigo AS permiso
     FROM central.usuario_rol ur
     JOIN central.rol r
          ON r.rol_id = ur.rol_id AND r.org_id = $2 AND r.estado = 'activo'
     JOIN central.rol_permiso rp
          ON rp.rol_id = r.rol_id AND rp.permitir = true
     JOIN central.permiso p
          ON p.permiso_id = rp.permiso_id AND p.estado = 'activo'
     WHERE ur.usuario_id = $1 AND ur.activo = true`,
    [usuario_id, org_id]
  );

  const roles    = [...new Set(rows.map(r => r.rol))];
  const permisos = rows.map(r => r.permiso);
  return { roles, permisos };
}

/** Convierte string de duración JWT ('15m', '7d', '8h') a milisegundos */
function ms(str) {
  const map = { s: 1000, m: 60_000, h: 3_600_000, d: 86_400_000 };
  const match = String(str).match(/^(\d+)([smhd])$/);
  if (!match) throw new Error(`Formato de duración JWT inválido: ${str}`);
  return parseInt(match[1]) * map[match[2]];
}

// ── login ──────────────────────────────────────────────────────────────────

async function login(email, password) {
  // JOIN con credencial para obtener hash y debe_cambiar
  const { rows } = await pool.query(
    `SELECT u.usuario_id,
            u.org_id,
            u.nombres || ' ' || u.apellidos AS nombre,
            u.email,
            u.estado,
            c.password_hash,
            c.debe_cambiar
     FROM central.usuario u
     JOIN central.credencial c ON c.usuario_id = u.usuario_id
     WHERE lower(u.email) = lower($1)`,
    [email]
  );

  const usuario = rows[0];
  if (!usuario) throw new UnauthorizedError('Credenciales inválidas');

  if (usuario.estado === 'dado_de_baja')
    throw new UnauthorizedError('Cuenta dada de baja');
  if (usuario.estado !== 'activo')
    throw new UnauthorizedError('Cuenta inactiva — contacte al administrador');

  const valido = await bcrypt.compare(password, usuario.password_hash);

  const client = await pool.connect();
  try {
    // Registrar intento (exitoso o fallido) en bitácora
    await client.query(
      `INSERT INTO central.usuario_evento
         (usuario_id, tipo, exito, detalle)
       VALUES ($1, $2, $3, $4::jsonb)`,
      [
        usuario.usuario_id,
        valido ? 'ingreso' : 'fallo-credencial',
        valido,
        JSON.stringify({ via: 'password', email }),
      ]
    );

    if (!valido) throw new UnauthorizedError('Credenciales inválidas');

    const { roles, permisos } = await cargarRolesYPermisos(client, usuario.usuario_id, usuario.org_id);

    // Obtener el cliente OAuth2 interno del web app
    const { rows: clientRows } = await client.query(
      `SELECT cliente_id FROM oauth.credencial_cliente WHERE client_id = $1`,
      [WEB_CLIENT_ID]
    );
    const clienteId = clientRows[0]?.cliente_id;
    if (!clienteId) throw new AppError('Cliente OAuth2 interno no configurado', 500);

    const payload      = buildPayload(usuario, roles, permisos);
    const accessToken  = signAccess(payload);
    const refreshValor = crypto.randomBytes(40).toString('hex');
    const expiraEn     = new Date(Date.now() + ms(env.jwtRefreshExpiresIn));

    await client.query(
      `INSERT INTO oauth.refresh_token
         (valor, cliente_id, usuario_id, org_id, scope, expira_en, revocado)
       VALUES ($1, $2, $3, $4, 'all', $5, false)`,
      [refreshValor, clienteId, usuario.usuario_id, usuario.org_id, expiraEn]
    );

    return {
      accessToken,
      refreshToken: refreshValor,
      debeCambiar:  usuario.debe_cambiar,
      usuario: {
        id:     usuario.usuario_id,
        nombre: usuario.nombre,
        email:  usuario.email,
        org_id: usuario.org_id,
        roles,
        permisos,
      },
    };
  } finally {
    client.release();
  }
}

// ── refresh ────────────────────────────────────────────────────────────────

async function refresh(refreshValor) {
  const { rows } = await pool.query(
    `SELECT rt.token_id,
            rt.usuario_id,
            rt.org_id,
            rt.cliente_id,
            rt.expira_en,
            rt.revocado,
            u.estado,
            u.nombres || ' ' || u.apellidos AS nombre,
            u.email
     FROM oauth.refresh_token rt
     JOIN central.usuario u ON u.usuario_id = rt.usuario_id
     WHERE rt.valor = $1`,
    [refreshValor]
  );

  const token = rows[0];
  if (!token)                     throw new UnauthorizedError('Refresh token inválido');
  if (token.revocado)             throw new UnauthorizedError('Refresh token revocado');
  if (token.expira_en < new Date()) throw new UnauthorizedError('Refresh token expirado');
  if (token.estado !== 'activo')  throw new UnauthorizedError('Cuenta inactiva');

  const client = await pool.connect();
  try {
    // Rotación: revocar el token anterior (mantiene chk_revocado_coherente)
    await client.query(
      `UPDATE oauth.refresh_token
       SET revocado = true, revocado_en = now()
       WHERE token_id = $1`,
      [token.token_id]
    );

    const { roles, permisos } = await cargarRolesYPermisos(client, token.usuario_id, token.org_id);
    const payload      = buildPayload(token, roles, permisos);
    const accessToken  = signAccess(payload);
    const nuevoValor   = crypto.randomBytes(40).toString('hex');
    const expiraEn     = new Date(Date.now() + ms(env.jwtRefreshExpiresIn));

    await client.query(
      `INSERT INTO oauth.refresh_token
         (valor, cliente_id, usuario_id, org_id, scope, expira_en, revocado)
       VALUES ($1, $2, $3, $4, 'all', $5, false)`,
      [nuevoValor, token.cliente_id, token.usuario_id, token.org_id, expiraEn]
    );

    return { accessToken, refreshToken: nuevoValor };
  } finally {
    client.release();
  }
}

// ── logout ─────────────────────────────────────────────────────────────────

async function logout(refreshValor, rawAccessToken) {
  const client = await pool.connect();
  try {
    if (refreshValor) {
      await client.query(
        `UPDATE oauth.refresh_token
         SET revocado = true, revocado_en = now()
         WHERE valor = $1 AND NOT revocado`,
        [refreshValor]
      );
    }

    // Blacklist del access token por su jti
    if (rawAccessToken) {
      const decoded = jwt.decode(rawAccessToken);
      if (decoded?.jti && decoded?.exp) {
        await client.query(
          `INSERT INTO oauth.token_revocado (jti, usuario_id, motivo, expira_en)
           VALUES ($1, $2, 'logout', to_timestamp($3))
           ON CONFLICT DO NOTHING`,
          [decoded.jti, decoded.sub ?? null, decoded.exp]
        );
      }
    }
  } finally {
    client.release();
  }
}

// ── cambiar password ───────────────────────────────────────────────────────

async function cambiarPassword(usuario_id, passwordActual, passwordNuevo) {
  const { rows } = await pool.query(
    `SELECT password_hash FROM central.credencial WHERE usuario_id = $1`,
    [usuario_id]
  );

  if (!rows[0]) throw new AppError('Credencial no encontrada', 404);

  const valido = await bcrypt.compare(passwordActual, rows[0].password_hash);
  if (!valido) throw new UnauthorizedError('Contraseña actual incorrecta');

  const hash   = await bcrypt.hash(passwordNuevo, 12);
  const client = await pool.connect();
  try {
    await client.query(
      `UPDATE central.credencial
       SET password_hash = $1, debe_cambiar = false, rotado_en = now()
       WHERE usuario_id = $2`,
      [hash, usuario_id]
    );

    await client.query(
      `INSERT INTO central.usuario_evento
         (usuario_id, tipo, exito, detalle)
       VALUES ($1, 'cambio-credencial', true, '{}')`,
      [usuario_id]
    );
  } finally {
    client.release();
  }
}

module.exports = { login, refresh, logout, cambiarPassword };

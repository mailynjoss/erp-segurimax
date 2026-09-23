'use strict';

const jwt = require('jsonwebtoken');
const pool = require('../../config/db');
const env = require('../../config/env');
const { UnauthorizedError, AppError } = require('../errors');

// ── Verifica el Access Token en el header Authorization: Bearer <token> ────
async function requireAuth(req, res, next) {
  const header = req.headers.authorization || '';
  const [scheme, token] = header.split(' ');

  if (scheme !== 'Bearer' || !token)
    return next(new UnauthorizedError('Token no provisto'));

  let payload;
  try {
    payload = jwt.verify(token, env.jwtSecret);
  } catch {
    return next(new UnauthorizedError('Token inválido o expirado'));
  }

  // Verificar blacklist (solo si el token tiene jti)
  if (payload.jti) {
    const { rows } = await pool.query(
      `SELECT 1 FROM oauth.token_revocado WHERE jti = $1`,
      [payload.jti]
    ).catch(() => ({ rows: [] }));

    if (rows.length) return next(new UnauthorizedError('Token revocado'));
  }

  req.usuario = payload;
  next();
}

// ── Exige que req.usuario tenga al menos uno de los roles dados ────────────
function requireRole(...roles) {
  return (req, res, next) => {
    const tieneRol = req.usuario?.roles?.some(r => roles.includes(r));
    if (!tieneRol)
      return next(new UnauthorizedError('Rol insuficiente para esta acción'));
    next();
  };
}

// ── Exige que req.usuario tenga el permiso exacto (modulo.accion) ──────────
function requirePermiso(permiso) {
  return (req, res, next) => {
    const tiene = req.usuario?.permisos?.includes(permiso);
    if (!tiene)
      return next(new UnauthorizedError(`Permiso requerido: ${permiso}`));
    next();
  };
}

// ── Multi-tenant: verifica que el recurso solicitado pertenece a la org ────
// Uso: router.get('/:org_id/algo', requireAuth, requireOrg(), handler)
function requireOrg() {
  return (req, res, next) => {
    const orgParam = parseInt(req.params.org_id, 10);
    if (!orgParam) return next();                    // ruta sin org_id en params
    if (req.usuario.org_id !== orgParam)
      return next(new AppError('Acceso denegado a esta organización', 403));
    next();
  };
}

module.exports = { requireAuth, requireRole, requirePermiso, requireOrg };

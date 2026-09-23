'use strict';

const authService = require('./auth.service');

async function loginHandler(req, res, next) {
  try {
    const { email, password } = req.body;
    if (!email || !password)
      return res.status(400).json({ error: 'email y password son obligatorios' });

    const result = await authService.login(email, password);
    res.json(result);
  } catch (err) {
    next(err);
  }
}

async function refreshHandler(req, res, next) {
  try {
    const { refreshToken } = req.body;
    if (!refreshToken)
      return res.status(400).json({ error: 'refreshToken es obligatorio' });

    const result = await authService.refresh(refreshToken);
    res.json(result);
  } catch (err) {
    next(err);
  }
}

async function logoutHandler(req, res, next) {
  try {
    const { refreshToken } = req.body;
    // El jti del access token viene en el header Authorization
    const raw = (req.headers.authorization || '').replace('Bearer ', '');
    await authService.logout(refreshToken, raw || null);
    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
}

async function cambiarPasswordHandler(req, res, next) {
  try {
    const { passwordActual, passwordNuevo } = req.body;
    if (!passwordActual || !passwordNuevo)
      return res.status(400).json({ error: 'passwordActual y passwordNuevo son obligatorios' });

    await authService.cambiarPassword(req.usuario.sub, passwordActual, passwordNuevo);
    res.json({ ok: true });
  } catch (err) {
    next(err);
  }
}

module.exports = { loginHandler, refreshHandler, logoutHandler, cambiarPasswordHandler };

'use strict';

const express = require('express');
const { loginHandler, refreshHandler, logoutHandler, cambiarPasswordHandler } = require('./auth.controller');
const { requireAuth } = require('../shared/middlewares/auth');

const router = express.Router();

router.post('/login',           loginHandler);
router.post('/refresh',         refreshHandler);
router.post('/logout',          requireAuth, logoutHandler);
router.post('/cambiar-password', requireAuth, cambiarPasswordHandler);

module.exports = router;

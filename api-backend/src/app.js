const express = require('express');
const cors = require('cors');
const env = require('./config/env');
const authRoutes = require('./auth/auth.routes');
const inventarioRoutes = require('./inventario/inventario.routes');
const { requireAuth } = require('./shared/middlewares/auth');
const errorHandler = require('./shared/middlewares/errorHandler');

const app = express();

app.use(cors({ origin: env.corsOrigin }));
app.use(express.json());

app.get('/health', (req, res) => res.json({ ok: true }));

app.use('/api/auth', authRoutes);
app.use('/api', requireAuth, inventarioRoutes);

app.use(errorHandler);

module.exports = app;

require('dotenv').config();

function required(name) {
  const value = process.env[name];
  if (!value) throw new Error(`Falta la variable de entorno ${name}`);
  return value;
}

module.exports = {
  port:                process.env.PORT || 4000,
  databaseUrl:         required('DATABASE_URL'),
  jwtSecret:           required('JWT_SECRET'),
  jwtExpiresIn:        process.env.JWT_EXPIRES_IN         || '15m',
  jwtRefreshSecret:    required('JWT_REFRESH_SECRET'),
  jwtRefreshExpiresIn: process.env.JWT_REFRESH_EXPIRES_IN || '7d',
  corsOrigin:          process.env.CORS_ORIGIN || 'http://localhost:3000',
};

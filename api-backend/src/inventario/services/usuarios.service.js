const prisma = require('../../config/prisma');
const bcrypt = require('bcryptjs');
const { AppError } = require('../../shared/errors');

async function listar() {
  return prisma.usuario.findMany({
    select: { id: true, nombre: true, email: true, rol: true, createdAt: true },
    orderBy: { nombre: 'asc' },
  });
}

async function crear({ nombre, email, password, rol }) {
  if (!nombre || !email || !password) throw new AppError('nombre, email y password son requeridos');
  const existe = await prisma.usuario.findUnique({ where: { email } });
  if (existe) throw new AppError('El email ya está registrado', 409);
  const passwordHash = await bcrypt.hash(password, 12);
  return prisma.usuario.create({
    data: { nombre, email, passwordHash, rol: rol || 'TECNICO' },
    select: { id: true, nombre: true, email: true, rol: true, createdAt: true },
  });
}

async function actualizar(id, { nombre, email, rol }) {
  const usuario = await prisma.usuario.findUnique({ where: { id } });
  if (!usuario) throw new AppError('Usuario no encontrado', 404);
  return prisma.usuario.update({
    where: { id },
    data: { nombre, email, rol },
    select: { id: true, nombre: true, email: true, rol: true },
  });
}

async function cambiarPassword(id, { passwordActual, passwordNueva }) {
  const usuario = await prisma.usuario.findUnique({ where: { id } });
  if (!usuario) throw new AppError('Usuario no encontrado', 404);
  const valida = await bcrypt.compare(passwordActual, usuario.passwordHash);
  if (!valida) throw new AppError('Contraseña actual incorrecta', 401);
  const passwordHash = await bcrypt.hash(passwordNueva, 12);
  await prisma.usuario.update({ where: { id }, data: { passwordHash } });
  return { ok: true };
}

async function eliminar(id) {
  const usuario = await prisma.usuario.findUnique({ where: { id } });
  if (!usuario) throw new AppError('Usuario no encontrado', 404);
  await prisma.usuario.delete({ where: { id } });
  return { ok: true };
}

module.exports = { listar, crear, actualizar, cambiarPassword, eliminar };

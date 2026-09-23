const prisma = require('../../config/prisma');
const { ConflictError, NotFoundError } = require('../../shared/errors');

async function listarProductos(q) {
  return prisma.producto.findMany({
    where: q
      ? { OR: [{ codigo: { contains: q, mode: 'insensitive' } }, { nombre: { contains: q, mode: 'insensitive' } }] }
      : undefined,
    orderBy: { nombre: 'asc' },
  });
}

async function crearProducto(data) {
  const existente = await prisma.producto.findUnique({ where: { codigo: data.codigo } });
  if (existente) throw new ConflictError('Ese código ya existe');

  const producto = await prisma.producto.create({
    data: {
      codigo: data.codigo,
      nombre: data.nombre,
      categoria: data.categoria || 'NO DEFINIDO',
      marca: data.marca || 'NO DEFINIDO',
      pvp: data.pvp || 0,
      stockMinimo: data.stockMinimo || 0,
    },
  });

  await prisma.stock.createMany({
    data: [
      { productoId: producto.id, bodega: 'PRINCIPAL', cantidad: 0 },
      { productoId: producto.id, bodega: 'MALETA_MANTENIMIENTO', cantidad: 0 },
    ],
  });

  return producto;
}

async function actualizarProducto(id, data) {
  const producto = await prisma.producto.findUnique({ where: { id } });
  if (!producto) throw new NotFoundError('Producto no encontrado');

  return prisma.producto.update({
    where: { id },
    data: {
      ...(data.pvp !== undefined ? { pvp: data.pvp } : {}),
      ...(data.stockMinimo !== undefined ? { stockMinimo: data.stockMinimo } : {}),
    },
  });
}

module.exports = { listarProductos, crearProducto, actualizarProducto };

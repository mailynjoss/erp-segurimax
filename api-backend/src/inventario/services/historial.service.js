const prisma = require('../../config/prisma');

async function listarOrdenes({ placa, tecnico, fechaDesde, fechaHasta, pagina = 1, limite = 20 }) {
  const skip = (pagina - 1) * limite;
  const where = {};

  if (placa) where.placa = { contains: placa.toUpperCase() };
  if (tecnico) where.tecnico = { contains: tecnico, mode: 'insensitive' };
  if (fechaDesde || fechaHasta) {
    where.fecha = {};
    if (fechaDesde) where.fecha.gte = new Date(fechaDesde);
    if (fechaHasta) where.fecha.lte = new Date(fechaHasta);
  }

  const [total, items] = await prisma.$transaction([
    prisma.ordenTrabajo.count({ where }),
    prisma.ordenTrabajo.findMany({
      where,
      include: {
        usuario: { select: { nombre: true } },
        detalles: {
          include: { producto: { select: { codigo: true, nombre: true } } },
        },
      },
      orderBy: { createdAt: 'desc' },
      skip,
      take: limite,
    }),
  ]);

  return { total, pagina, limite, items };
}

module.exports = { listarOrdenes };

const prisma = require('../../config/prisma');

// ── Vehículos ──────────────────────────────────────────────────────────────

async function listarVehiculos({ estado, busqueda } = {}) {
  const where = {};
  if (estado) where.estado = estado;
  if (busqueda) {
    where.OR = [
      { placa: { contains: busqueda.toUpperCase() } },
      { modelo: { contains: busqueda, mode: 'insensitive' } },
      { numeroUnidad: { contains: busqueda, mode: 'insensitive' } },
    ];
  }

  const vehiculos = await prisma.vehiculo.findMany({
    where,
    orderBy: { placa: 'asc' },
    include: {
      asignaciones: {
        where: { fechaFin: null },
        include: { cooperativa: true, agencia: true },
        take: 1,
      },
    },
  });

  return vehiculos.map((v) => ({
    ...v,
    asignacionVigente: v.asignaciones[0] ?? null,
    asignaciones: undefined,
  }));
}

async function obtenerVehiculo(id) {
  const v = await prisma.vehiculo.findUnique({
    where: { id: Number(id) },
    include: {
      asignaciones: {
        orderBy: { fechaInicio: 'desc' },
        include: { cooperativa: true, agencia: true, usuario: { select: { nombre: true } } },
      },
    },
  });
  if (!v) throw new Error('Vehículo no encontrado');
  return v;
}

async function crearVehiculo(data) {
  const { placa, ...rest } = data;
  return prisma.vehiculo.create({
    data: { placa: placa.toUpperCase(), ...rest },
  });
}

async function actualizarVehiculo(id, data) {
  if (data.placa) data.placa = data.placa.toUpperCase();
  return prisma.vehiculo.update({
    where: { id: Number(id) },
    data,
  });
}

// ── Cooperativas ───────────────────────────────────────────────────────────

async function listarCooperativas() {
  const coops = await prisma.cooperativa.findMany({
    where: { activa: true },
    orderBy: { nombre: 'asc' },
    include: {
      agencias: { where: { activa: true }, select: { id: true } },
      asignaciones: { where: { fechaFin: null }, select: { id: true } },
    },
  });

  return coops.map((c) => ({
    id: c.id,
    nombre: c.nombre,
    ruc: c.ruc,
    contacto: c.contacto,
    totalAgencias: c.agencias.length,
    totalMotos: c.asignaciones.length,
  }));
}

async function crearCooperativa(data) {
  return prisma.cooperativa.create({ data });
}

// ── Agencias ───────────────────────────────────────────────────────────────

async function listarAgencias(cooperativaId) {
  const agencias = await prisma.agencia.findMany({
    where: { cooperativaId: Number(cooperativaId), activa: true },
    orderBy: { nombre: 'asc' },
    include: {
      asignaciones: {
        where: { fechaFin: null },
        include: { vehiculo: { select: { placa: true, marca: true, modelo: true, estado: true, numeroUnidad: true } } },
      },
    },
  });
  return agencias;
}

async function crearAgencia(cooperativaId, data) {
  return prisma.agencia.create({
    data: { ...data, cooperativaId: Number(cooperativaId) },
  });
}

// ── Asignaciones ───────────────────────────────────────────────────────────

async function registrarAsignacion(data, usuarioId) {
  const { vehiculoId, cooperativaId, agenciaId, conductor, fechaInicio, motivoCambio } = data;

  return prisma.$transaction(async (tx) => {
    // Cierra la asignación vigente si existe
    await tx.asignacionMoto.updateMany({
      where: { vehiculoId: Number(vehiculoId), fechaFin: null },
      data: { fechaFin: new Date(fechaInicio) },
    });

    return tx.asignacionMoto.create({
      data: {
        vehiculoId: Number(vehiculoId),
        cooperativaId: Number(cooperativaId),
        agenciaId: Number(agenciaId),
        conductor,
        fechaInicio: new Date(fechaInicio),
        motivoCambio: motivoCambio ?? null,
        usuarioId: usuarioId ?? null,
      },
      include: { cooperativa: true, agencia: true },
    });
  });
}

async function historialAsignaciones(vehiculoId) {
  return prisma.asignacionMoto.findMany({
    where: { vehiculoId: Number(vehiculoId) },
    orderBy: { fechaInicio: 'desc' },
    include: {
      cooperativa: { select: { nombre: true } },
      agencia: { select: { nombre: true } },
      usuario: { select: { nombre: true } },
    },
  });
}

module.exports = {
  listarVehiculos,
  obtenerVehiculo,
  crearVehiculo,
  actualizarVehiculo,
  listarCooperativas,
  crearCooperativa,
  listarAgencias,
  crearAgencia,
  registrarAsignacion,
  historialAsignaciones,
};

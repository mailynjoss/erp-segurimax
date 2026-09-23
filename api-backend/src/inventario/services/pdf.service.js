const PDFDocument = require('pdfkit');
const prisma = require('../../config/prisma');

const NAVY = '#1F3D2E';
const GOLD = '#C9962A';
const MUTED = '#6E7B72';
const LINE = '#E2E5DE';

function alertaLlanta(mm) {
  if (mm == null) return null;
  if (mm <= 2) return 'CAMBIO INMEDIATO';
  if (mm <= 4) return 'PROGRAMAR CAMBIO';
  return 'OK';
}

async function generarPdfOrden(ordenId) {
  const orden = await prisma.ordenTrabajo.findUnique({
    where: { id: ordenId },
    include: {
      usuario: { select: { nombre: true } },
      detalles: { include: { producto: { select: { codigo: true, nombre: true, pvp: true } } } },
    },
  });
  if (!orden) throw new Error('Orden no encontrada');

  const doc = new PDFDocument({ size: 'A4', margin: 45, info: { Title: `OT ${orden.numero}` } });
  const chunks = [];
  doc.on('data', (c) => chunks.push(c));

  const W = doc.page.width - 90; // ancho útil

  // ── Encabezado ──────────────────────────────────────────
  doc.rect(45, 40, W, 58).fill(NAVY);
  doc.fillColor('#FFFFFF').font('Helvetica-Bold').fontSize(15)
    .text('SERLOGIN SERVICIO DE MOVILIZACIÓN S.A.S.', 55, 50, { width: W - 10 });
  doc.font('Helvetica').fontSize(9).fillColor(GOLD)
    .text('INFORME DE SERVICIO DE MANTENIMIENTO', 55, 70);
  doc.fillColor('#FFFFFF').fontSize(10)
    .text(`No. ${orden.numero}`, 55, 82);

  let y = 115;

  // ── Datos generales ──────────────────────────────────────
  function sectionTitle(title) {
    doc.rect(45, y, W, 18).fill(NAVY);
    doc.fillColor('#FFFFFF').font('Helvetica-Bold').fontSize(9)
      .text(title.toUpperCase(), 50, y + 5);
    y += 22;
  }

  function row(label, value, col2label, col2value) {
    const halfW = (W - 10) / 2;
    doc.font('Helvetica-Bold').fontSize(8.5).fillColor(MUTED).text(label, 45, y);
    doc.font('Helvetica').fillColor('#1C2620').text(value ?? '—', 45, y + 10, { width: halfW });
    if (col2label) {
      doc.font('Helvetica-Bold').fontSize(8.5).fillColor(MUTED).text(col2label, 45 + halfW + 10, y);
      doc.font('Helvetica').fillColor('#1C2620').text(col2value ?? '—', 45 + halfW + 10, y + 10, { width: halfW });
    }
    y += 26;
  }

  function hline() {
    doc.moveTo(45, y).lineTo(45 + W, y).stroke(LINE);
    y += 6;
  }

  const fechaStr = orden.fecha instanceof Date
    ? orden.fecha.toLocaleDateString('es-EC', { day: '2-digit', month: '2-digit', year: 'numeric' })
    : String(orden.fecha).slice(0, 10);

  sectionTitle('1. Identificación del servicio');
  row('Placa del vehículo', orden.placa, 'Fecha del servicio', fechaStr);
  row('KM del odómetro', orden.km != null ? `${orden.km.toLocaleString()} km` : '—', 'KM anterior', orden.kmAnterior != null ? `${orden.kmAnterior.toLocaleString()} km` : '—');
  row('Técnico responsable', orden.tecnico, 'Usuario sistema', orden.usuario?.nombre);
  hline();

  // ── Servicios fijos ──────────────────────────────────────
  sectionTitle('2. Servicios fijos realizados');
  const fijos = [
    ['Limpieza de filtro de aire', orden.svFiltroAire],
    ['Lubricación de cadena', orden.svLubricCadena],
    ['Revisión de frenos delantero', orden.svFrenoDelantero],
    ['Revisión de frenos trasero', orden.svFrenoTrasero],
    ['Engrase general', orden.svEngraseGeneral],
  ];
  const col = W / 2 - 5;
  fijos.forEach(([label, val], i) => {
    const cx = i % 2 === 0 ? 45 : 45 + col + 10;
    if (i % 2 === 0 && i > 0) y += 18;
    doc.circle(cx + 5, y + 5, 5).fill(val ? '#1e8449' : '#E2E5DE');
    doc.font(val ? 'Helvetica-Bold' : 'Helvetica').fontSize(8.5)
      .fillColor(val ? '#1e8449' : MUTED)
      .text(String(label), cx + 14, y + 1, { width: col - 20 });
  });
  y += 22;
  hline();

  // ── Mediciones ───────────────────────────────────────────
  sectionTitle('3. Mediciones técnicas');
  const meds = [
    ['MM llanta delantera', orden.medMmDelantera, alertaLlanta(orden.medMmDelantera)],
    ['MM llanta trasera', orden.medMmTrasera, alertaLlanta(orden.medMmTrasera)],
    ['Batería (V)', orden.medBateria, orden.medBateria != null ? (orden.medBateria >= 12.0 ? 'OK' : 'REVISAR') : null],
    ['Compresión (PSI)', orden.medCompresion, orden.medCompresion != null ? (orden.medCompresion >= 120 && orden.medCompresion <= 160 ? 'OK' : 'FUERA RANGO') : null],
    ['Bujía (Ω)', orden.medBujia, null],
  ];
  meds.forEach(([label, val, alert]) => {
    const alertColor = alert === 'CAMBIO INMEDIATO' || alert === 'FUERA RANGO' ? '#C0392B'
      : alert === 'PROGRAMAR CAMBIO' || alert === 'REVISAR' ? '#B9770E' : '#1e8449';
    doc.font('Helvetica-Bold').fontSize(8).fillColor(MUTED).text(String(label), 45, y);
    doc.font('Helvetica-Bold').fontSize(9).fillColor('#1C2620')
      .text(val != null ? String(val) : '—', 200, y);
    if (alert && val != null) {
      doc.font('Helvetica-Bold').fontSize(7.5).fillColor(alertColor)
        .text(`● ${alert}`, 260, y + 1);
    }
    y += 14;
  });
  y += 4;
  hline();

  // ── Servicios variables ──────────────────────────────────
  const variablesActivos = [
    orden.svCambioAceite && `Cambio de aceite${orden.svTipoAceite ? ` (${orden.svTipoAceite})` : ''}`,
    orden.svCambioTubo && 'Cambio de tubo',
    orden.svLlantaDelantera && 'Cambio de llanta delantera',
    orden.svLlantaTrasera && 'Cambio de llanta trasera',
    orden.svKitArrastre && 'Kit de arrastre (piñón + corona + cadena)',
  ].filter(Boolean);

  if (variablesActivos.length) {
    sectionTitle('4. Servicios variables realizados');
    variablesActivos.forEach((sv) => {
      doc.circle(50, y + 5, 3).fill(GOLD);
      doc.font('Helvetica').fontSize(8.5).fillColor('#1C2620').text(String(sv), 60, y + 1);
      y += 14;
    });
    y += 4;
    hline();
  }

  // ── Repuestos ─────────────────────────────────────────────
  if (orden.detalles.length) {
    sectionTitle('5. Repuestos utilizados');

    // Cabecera tabla
    doc.rect(45, y, W, 16).fill('#F4F2EC');
    doc.font('Helvetica-Bold').fontSize(8).fillColor(NAVY);
    doc.text('Código', 50, y + 4);
    doc.text('Descripción', 110, y + 4);
    doc.text('Cant.', 370, y + 4);
    doc.text('P.U.', 410, y + 4);
    doc.text('Total', 455, y + 4);
    y += 16;

    let subtotal = 0;
    orden.detalles.forEach((d, i) => {
      const bg = i % 2 === 0 ? '#FFFFFF' : '#F9FAF8';
      const total = d.cantidad * Number(d.producto.pvp);
      subtotal += total;
      doc.rect(45, y, W, 14).fill(bg);
      doc.font('Helvetica').fontSize(8).fillColor('#1C2620');
      doc.text(d.producto.codigo, 50, y + 3);
      doc.text(d.producto.nombre, 110, y + 3, { width: 250 });
      doc.text(String(d.cantidad), 370, y + 3);
      doc.text(`$${Number(d.producto.pvp).toFixed(2)}`, 410, y + 3);
      doc.text(`$${total.toFixed(2)}`, 455, y + 3);
      y += 14;
    });

    doc.rect(45, y, W, 18).fill('#F4F2EC');
    doc.font('Helvetica-Bold').fontSize(9).fillColor(NAVY)
      .text('SUBTOTAL REPUESTOS', 50, y + 5)
      .text(`$${subtotal.toFixed(2)}`, 455, y + 5);
    y += 22;
    hline();
  }

  // ── Observaciones ─────────────────────────────────────────
  if (orden.observaciones || orden.llantaPendienteConductor) {
    sectionTitle('6. Observaciones');
    if (orden.observaciones) {
      doc.font('Helvetica').fontSize(8.5).fillColor('#1C2620')
        .text(orden.observaciones, 45, y, { width: W });
      y += doc.heightOfString(orden.observaciones, { width: W }) + 6;
    }
    if (orden.llantaPendienteConductor) {
      doc.font('Helvetica-Bold').fontSize(8.5).fillColor('#B9770E')
        .text('⚠ Llanta pendiente por gestión del conductor', 45, y);
      y += 14;
    }
    hline();
  }

  // ── Firma ──────────────────────────────────────────────────
  if (y > doc.page.height - 120) doc.addPage();
  y = Math.max(y, doc.page.height - 110);
  doc.moveTo(45, y + 30).lineTo(210, y + 30).stroke(NAVY);
  doc.moveTo(280, y + 30).lineTo(45 + W, y + 30).stroke(NAVY);
  doc.font('Helvetica').fontSize(8).fillColor(MUTED)
    .text('Firma técnico responsable', 45, y + 33)
    .text('Firma cliente / jefe de agencia', 280, y + 33);

  // Pie de página
  doc.fontSize(7).fillColor(MUTED)
    .text('SERLOGIN SERVICIO DE MOVILIZACIÓN S.A.S.  ·  Documento generado automáticamente', 45, doc.page.height - 35, { width: W, align: 'center' });

  doc.end();

  return new Promise((resolve) => {
    doc.on('end', () => resolve(Buffer.concat(chunks)));
  });
}

module.exports = { generarPdfOrden };

export interface Producto {
  id: number;
  codigo: string;
  nombre: string;
  categoria: string;
  marca: string;
  pvp: number;
  stockMinimo: number;
}

export interface InventarioFila {
  productoId: number;
  codigo: string;
  producto: string;
  categoria: string;
  marca: string;
  principal: number;
  maleta: number;
  total: number;
  min: number;
  pvp: number;
  estado: 'ok' | 'neg' | 'vac' | 'low';
}

export interface DashboardData {
  kpis: {
    productos: number;
    stockTotal: number;
    valorInventario: number;
    bajoMinimo: number;
    maletasNegativas: number;
    maletasVacias: number;
  };
  reposicion: { productoId: number; codigo: string; producto: string; total: number; min: number; faltan: number }[];
  atencion: { productoId: number; codigo: string; producto: string; principal: number; maleta: number; estado: 'NEGATIVO' | 'VACIA' }[];
}

export interface OrdenListItem {
  id: number;
  numero: string;
  placa: string;
  tecnico: string;
  fecha: string;
  km: number | null;
  kmAnterior: number | null;
  observacion: string;
  svFiltroAire: boolean;
  svLubricCadena: boolean;
  svFrenoDelantero: boolean;
  svFrenoTrasero: boolean;
  svEngraseGeneral: boolean;
  svCambioAceite: boolean;
  svTipoAceite: string | null;
  svCambioTubo: boolean;
  svLlantaDelantera: boolean;
  svLlantaTrasera: boolean;
  svKitArrastre: boolean;
  medMmDelantera: string | null;
  medMmTrasera: string | null;
  medBateria: string | null;
  medCompresion: number | null;
  medBujia: number | null;
  llantaPendienteConductor: boolean;
  createdAt: string;
  usuario: { nombre: string } | null;
  detalles: Array<{
    id: number;
    cantidad: number;
    producto: { codigo: string; nombre: string };
  }>;
}

export interface OrdenListResponse {
  total: number;
  pagina: number;
  limite: number;
  items: OrdenListItem[];
}

export interface Usuario {
  id: number;
  nombre: string;
  email: string;
  rol: 'ADMIN' | 'BODEGUERO' | 'TECNICO';
  createdAt: string;
}

export interface KardexFila {
  id: number;
  empresa: string;
  fecha: string;
  tipo: string;
  signo: '+' | '-';
  documento: string;
  codigoBodega: string;
  bodega: string;
  cantidad: number;
  valor: number;
  observacion: string;
  producto: string;
  codigo: string;
  acumulado: number;
}

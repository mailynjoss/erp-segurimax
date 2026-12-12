# Frontend web

Interfaz del ERP hecha con **Next.js 16** (App Router), **React 19** y TypeScript.

## Pantallas

| Ruta | Contenido |
|---|---|
| `/login` | Ingreso de usuarios. |
| `/dashboard` | Indicadores de inventario. |
| `/inventario` | Productos y stock por bodega. |
| `/compras` | Facturas de proveedores. |
| `/traslados` | Transferencias entre bodega principal y maletas. |
| `/kardex` | Movimientos de stock. |
| `/ordenes` | Órdenes de trabajo. |
| `/usuarios` | Gestión de usuarios. |

Los comprobantes imprimibles están en `src/components/comprobante`.

## Cómo correrlo

```bash
npm install
npm run dev        # http://localhost:3000
```

| Comando | Qué hace |
|---|---|
| `npm run build` | Compila para producción. |
| `npm start` | Sirve la versión compilada. |
| `npm run lint` | Revisa el código con ESLint. |

## Conexión con la API

Las llamadas salen a la dirección de `NEXT_PUBLIC_API_URL` (copia `.env.example` a `.env.local` y ajústala) (por defecto `http://localhost:4000/api`).
El backend Node que atendía esa dirección se retiró del repositorio, así que se necesita una API compatible.

## Estructura

```
src/
├── app/           Rutas y pantallas
├── components/    Componentes de interfaz y comprobantes
├── context/       Estado compartido (sesión y avisos)
└── lib/           Cliente de la API, formatos y tipos
```

# Serlogin ERP — Core de Inventario

Sistema de control de inventario de **Serlogin Servicio de Movilización S.A.S.** Resuelve de forma transaccional el movimiento de stock entre la **Bodega Principal (377)** y la **Maleta de Mantenimiento (385)**, sin permitir saldos negativos, con trazabilidad completa en Kardex y comprobantes imprimibles automáticos.

Reemplaza al prototipo `inventario_app.html` (localStorage, sin concurrencia, sin usuarios) por una arquitectura real: **Next.js + Node/Express + Prisma + PostgreSQL**.

## Stack

| Capa | Tecnología |
|---|---|
| Frontend | Next.js 14 (App Router) + TypeScript + Tailwind CSS |
| Backend | Node.js + Express, arquitectura modular por dominio |
| ORM | Prisma |
| Base de datos | PostgreSQL 16 |
| Auth | JWT (jsonwebtoken) + bcrypt |
| Eventos | `events` nativo de Node — bus interno para futuros módulos |

## Estructura

```
SISTEMA INVENTARIO/
├── docs/                 # Documentación técnica (arquitectura, BD, API, guía de modificación)
├── api-backend/          # Backend Node/Express + Prisma
└── web-frontend/         # Frontend Next.js
```

Base de datos: [docs/BASE_DE_DATOS.md](docs/BASE_DE_DATOS.md) (explicación), [docs/CONTEXTO_BD_IA.md](docs/CONTEXTO_BD_IA.md) (contexto para asistentes de IA), [api-backend/db/ddl_completo.sql](api-backend/db/ddl_completo.sql) y el plano [docs/PLANO_BD.html](docs/PLANO_BD.html).

## Las 3 puertas del negocio

1. **Compra** → entra stock a PRINCIPAL (+). Crea el producto si el código no existe.
2. **Traslado** → Principal → Maleta. Una sola operación transaccional genera Egreso(−) en Principal e Ingreso(+) en Maleta, con sus 2 comprobantes.
3. **Orden de Trabajo** → sale stock de MALETA (−). Bloquea si la cantidad pedida supera el stock disponible.

Cada movimiento queda en el **Kardex** (empresa, fecha, tipo, signo, documento, bodega, cantidad, valor, observación, producto, acumulado) y actualiza el **Tablero** (KPIs, reposición, alertas).

## Cómo correr el proyecto

### 1. Base de datos

Requiere PostgreSQL 16 corriendo en `localhost:5432`. La base `serlogin_erp` ya fue creada con el usuario `postgres`.

### 2. Backend

```bash
cd api-backend
npm install
cp .env.example .env        # ajustar DATABASE_URL/JWT_SECRET si hace falta
npx prisma migrate dev
npm run seed                 # carga los 377 productos + usuario admin
npm run dev                  # http://localhost:4000
```

Usuario semilla: `admin@serlogin.com` / `Serlogin2026!` (rol ADMIN, cambiar en producción).

### 3. Frontend

```bash
cd web-frontend
npm install
cp .env.local.example .env.local
npm run dev                  # http://localhost:3000
```

## Roadmap

- **Facturación** (`api-backend/src/facturacion`): firmado XML .p12 y WS del SRI Ecuador.
- **Contabilidad** (`api-backend/src/contabilidad`): asientos automáticos escuchando el evento `kardex.nuevo_movimiento`.

Ambos módulos están en V1 como carpetas con scaffold documentado, listos para implementarse sin tocar el núcleo de Inventario.

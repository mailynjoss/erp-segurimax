# Facturación SRI (futuro)

Carpeta preparada, sin lógica de negocio en V1.

Alcance previsto: firmado XML con certificado `.p12` y comunicación con los web services del SRI Ecuador para Compras/Ventas. Igual que `contabilidad`, no debe ser llamado desde `inventario` — se suscribe al bus de eventos (`shared/eventBus.js`) si necesita reaccionar a una Compra u Orden de Trabajo.

Estructura sugerida al implementarlo, siguiendo el mismo patrón que `inventario`:

```
facturacion/
├── facturacion.routes.js
├── controllers/
├── services/        # firmado .p12, construcción de XML, llamadas al WS del SRI
└── repository.js
```

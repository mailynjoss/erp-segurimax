# Contabilidad (futuro)

Carpeta preparada, sin lógica de negocio en V1.

Cuando se implemente, este módulo debe suscribirse al bus de eventos compartido en lugar de que `inventario` lo llame directamente:

```js
const eventBus = require('../shared/eventBus');

eventBus.on('kardex.nuevo_movimiento', async (movimiento) => {
  // generar el asiento contable correspondiente
});
```

Esto mantiene a `inventario` sin ninguna dependencia de `contabilidad` — se puede borrar este módulo entero sin romper las 3 puertas.

Estructura sugerida al implementarlo, siguiendo el mismo patrón que `inventario`:

```
contabilidad/
├── contabilidad.routes.js
├── controllers/
├── services/
└── repository.js
```

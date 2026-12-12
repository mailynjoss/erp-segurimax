# Documentación

## Qué leer según lo que necesites

| Necesito… | Lee |
|---|---|
| Entender la base de datos | [BASE_DE_DATOS.md](BASE_DE_DATOS.md) |
| Ver las tablas y cómo se relacionan | [PLANO_BD.html](PLANO_BD.html) (se abre con doble clic) |
| Conocer las reglas de flota | [ESQUEMA_FLOTA.md](ESQUEMA_FLOTA.md) |
| Saber qué cambió entre versiones | [CAMBIOS_BD.md](CAMBIOS_BD.md) |
| Conectar un backend a la base | [GUIA_INTEGRACION_BACKEND.md](GUIA_INTEGRACION_BACKEND.md) |
| Entender el login y la identidad | [central/AUTENTICACION_CENTRAL.md](central/AUTENTICACION_CENTRAL.md) |
| Dar contexto de la base a un asistente de IA | [CONTEXTO_BD_IA.md](CONTEXTO_BD_IA.md) |
| Levantar, migrar o probar la base | [../api-backend/db/README.md](../api-backend/db/README.md) |

## Vigentes

| Documento | Contenido |
|---|---|
| [BASE_DE_DATOS.md](BASE_DE_DATOS.md) | Explicación de la base: organizaciones, esquemas, reglas, RLS y cómo levantarla. |
| [ESQUEMA_FLOTA.md](ESQUEMA_FLOTA.md) | Tablas y reglas del esquema `flota` (v3.3). |
| [CAMBIOS_BD.md](CAMBIOS_BD.md) | Historial de versiones de `serlogin_erp`. |
| [GUIA_INTEGRACION_BACKEND.md](GUIA_INTEGRACION_BACKEND.md) | Cómo el trabajo de `flota-api` entra al sistema principal. |
| [CONTEXTO_BD_IA.md](CONTEXTO_BD_IA.md) | Referencia de tablas para asistentes de IA; su tabla se genera con `npm run plano`. |

## Planos y referencias generadas

Se regeneran con los comandos de [`api-backend/db/README.md`](../api-backend/db/README.md). No se editan a mano.

| `serlogin_erp` | `serlogin_central` |
|---|---|
| [PLANO_BD.html](PLANO_BD.html), [.docx](PLANO_BD.docx), [.pdf](PLANO_BD.pdf), [.png](PLANO_BD.png) | [PLANO_BD_CENTRAL.html](central/PLANO_BD_CENTRAL.html) |
| [PLANO_BD_HOJAS.html](PLANO_BD_HOJAS.html), [.pdf](PLANO_BD_HOJAS.pdf) | [PLANO_BD_CENTRAL_HOJAS.html](central/PLANO_BD_CENTRAL_HOJAS.html), [.pdf](central/PLANO_BD_CENTRAL_HOJAS.pdf) |
| [DDL_DETALLADO.html](DDL_DETALLADO.html), [.pdf](DDL_DETALLADO.pdf) | [DDL_DETALLADO_CENTRAL.html](central/DDL_DETALLADO_CENTRAL.html), [.pdf](central/DDL_DETALLADO_CENTRAL.pdf) |
| [PLANO_FLOTA.html](PLANO_FLOTA.html) | [FLUJOS_CENTRAL.html](central/FLUJOS_CENTRAL.html), [.pdf](central/FLUJOS_CENTRAL.pdf) |

## Históricos

Describen la v3.1 y sirven para entender decisiones pasadas. Para el estado actual, usa los vigentes.

| Documento | Contenido |
|---|---|
| [PLAN_FLOTA.md](PLAN_FLOTA.md) | Plan original del esquema de flota. |
| [PLAN_ORDENES.md](PLAN_ORDENES.md) | Plan para separar las órdenes de trabajo (hecho en la v3.2). |
| [GUIA_INTEGRACION_ORDENES_FLOTA.md](GUIA_INTEGRACION_ORDENES_FLOTA.md) | Integración del panel de órdenes con el esquema de flota. |
| [GUIA_DDL_SERLOGIN_v3.1.html](GUIA_DDL_SERLOGIN_v3.1.html), [.pdf](GUIA_DDL_SERLOGIN_v3.1.pdf) | Guía del DDL v3.1. |
| [DIAGRAMAS_FLUJOS_SERLOGIN_v3.1.html](DIAGRAMAS_FLUJOS_SERLOGIN_v3.1.html), [.pdf](DIAGRAMAS_FLUJOS_SERLOGIN_v3.1.pdf) | Flujos de la v3.1. |
| `INFORME_*.docx` | Informes a Gerencia de septiembre y octubre de 2026. |

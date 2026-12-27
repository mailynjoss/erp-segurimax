# Decisiones de la Fase 1

Lo que se definió con la Ing. Mailyn sobre los requerimientos y la propuesta económica del 8/12/2026. Cada decisión
dice qué cambia en el sistema. Las abiertas están al final.

## Tomadas

| # | Fecha | Tema | Decisión | Qué implica |
|---|---|---|---|---|
| D1 | 15/12/2026 | Backend | Java con Spring Boot, arquitectura hexagonal, en `backend/erp-api`. | Un solo motor para la web y la app. La prueba `ArquitecturaHexagonalTest` cuida las capas. |
| D2 | 15/12/2026 | Taller | Cada cooperativa tiene su propio taller: inventario, técnicos y maletas. | La orden de trabajo toma la cooperativa de la moto, y su técnico y su maleta son de esa cooperativa. Técnico y Vendedor son roles globales (migración central V011). |
| D3 | 27/12/2026 | Actas de recibí conforme | Hay **dos** actas: la de **entrega de la moto** (al asignarla o trasladarla) y la de **trabajo del taller** (al terminar una orden). | Falta la tabla en la base. Cada acta lleva la moto, el conductor, el enlace que firma el conductor, su estado y el PDF guardado en `comun.archivo`. |
| D4 | 27/12/2026 | Supervisor | El supervisor es un **usuario del sistema**. | Campo `supervisor_id` hacia `registry.usuario` en los registros que lo usen, activable por parámetro. Falta definir en qué registros va (ver A1). |
| D5 | 27/12/2026 | Jefes de agencia, gerencia y técnicos de la cooperativa | Se registran en una **ficha de personal**, tengan o no cuenta en el sistema. | Falta una tabla de personal: cooperativa, agencia, nombre, cargo y contacto. Son datos personales. |
| D6 | 27/12/2026 | Conductor y asignación | Los construye Claude en este repositorio (`backend/flota-api`). | Salen de la ruta del pasante. Van con sus pruebas, como el resto de flota. |
| D7 | 19/12/2026 | Repositorio | Todo el proyecto queda en `mailynjoss/erp-segurimax`, en una sola rama, `main`. El repositorio del pasante (`flota-api`) no se incluye. | El trabajo se hace en ramas cortas que vuelven a `main`. |

## Abiertas

| # | Tema | Qué hay que definir |
|---|---|---|
| A1 | Supervisor | En qué registros va: ¿moto, agencia, orden de trabajo, asignación? |
| A2 | Ficha de personal | ¿También para el personal de SERLOGIN, o solo para el de las cooperativas? |
| A3 | Actas | ¿El conductor firma desde un enlace sin cuenta (enlace de un solo uso), o entra con usuario? ¿Qué datos lleva cada acta? |
| A4 | Visibilidad del repositorio | `mailynjoss/erp-segurimax` hoy es **público**. |
| A5 | Segundo factor (TOTP) | ¿Entra en la Fase 1? |
| A6 | App móvil | Necesita su propio cliente de login; la base admite uno solo por entorno. |
| A7 | Historial con commits del pasante | Dos commits antiguos (19 y 20/11) siguen en el historial de `main`. |

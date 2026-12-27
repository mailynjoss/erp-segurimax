# Decisiones de la Fase 1

Lo que se definió con la Ing. Mailyn sobre los requerimientos y la propuesta económica del 8/12/2026. Cada decisión
dice qué cambia en el sistema. Las abiertas están al final.

## Tomadas

| # | Fecha | Tema | Decisión | Qué implica |
|---|---|---|---|---|
| D1 | 15/12/2026 | Backend | Java con Spring Boot, arquitectura hexagonal, en `backend/erp-api`. | Un solo motor para la web y la app. La prueba `ArquitecturaHexagonalTest` cuida las capas. |
| D2 | 15/12/2026 | Taller | Cada cooperativa tiene su propio taller: inventario, técnicos y maletas. | La orden de trabajo toma la cooperativa de la moto, y su técnico y su maleta son de esa cooperativa. Técnico y Vendedor son roles globales (migración central V011). |
| D3 | 27/12/2026 | Actas de recibí conforme | Hay **dos** actas: la de **entrega de la moto** (al asignarla o trasladarla) y la de **trabajo del taller** (al terminar una orden). | Falta la tabla en la base. Cada acta lleva la moto, el conductor, el enlace que firma el conductor, su estado y el PDF guardado en `comun.archivo`. |
| D4 | 27/12/2026 | Supervisor | El supervisor es un **usuario del sistema con el rol Supervisor**. En qué registros va queda pendiente de que lo apruebe el administrador. | Campo `supervisor_id` hacia `registry.usuario`, activable por parámetro, cuando se apruebe dónde va (ver A1). |
| D5 | 27/12/2026 | Jefes de agencia, gerencia y técnicos de la cooperativa | Se registran en una **ficha de personal**, tengan o no cuenta en el sistema. | Falta una tabla de personal: cooperativa, agencia, nombre, cargo y contacto. Son datos personales. |
| D6 | 27/12/2026 | Conductor y asignación | Los construye Claude en este repositorio (`backend/flota-api`). | Salen de la ruta del pasante. Van con sus pruebas, como el resto de flota. |
| D8 | 27/12/2026 | Firma de las actas | El conductor firma desde un **enlace de un solo uso**, sin cuenta: lo recibe por WhatsApp o correo, vence y no se reutiliza. | El enlace guarda solo la huella de su código (como los tokens de `central`), con vencimiento y uso único. |
| D9 | 27/12/2026 | Alcance de la ficha de personal | Una sola ficha para el personal de las **cooperativas y de SERLOGIN**. | La tabla de personal lleva la organización (cooperativa o SERLOGIN) y, si aplica, la agencia. |
| D10 | 27/12/2026 | Segundo factor (TOTP) | Queda para **después** de la Fase 1. | Mientras tanto, una cuenta con segundo factor activo no puede entrar (lo avisa con un error claro). |
| D7 | 19/12/2026 | Repositorio | Todo el proyecto queda en `mailynjoss/erp-segurimax`, en una sola rama, `main`. El repositorio del pasante (`flota-api`) no se incluye. | El trabajo se hace en ramas cortas que vuelven a `main`. |

## Abiertas

| # | Tema | Qué hay que definir |
|---|---|---|
| A1 | Supervisor | En qué registros va (moto, agencia, orden de trabajo, asignación): pendiente de aprobación del administrador. |
| A3 | Actas | Qué datos lleva cada acta (estado de la moto, km, accesorios, trabajos hechos) y cuánto dura el enlace. |
| A4 | Visibilidad del repositorio | `mailynjoss/erp-segurimax` hoy es **público**. |
| A6 | App móvil | Necesita su propio cliente de login; la base admite uno solo por entorno. |
| A7 | Historial con commits del pasante | Dos commits antiguos (19 y 20/11) siguen en el historial de `main`. |

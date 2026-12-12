# Backend

APIs del ERP en Java 17 y Spring Boot, con **arquitectura hexagonal**. Hoy hay una: [`flota-api`](flota-api).
Cada dominio de negocio (vehículo, agencia, cooperativa, traslado…) es un módulo con las mismas tres capas.

```
<dominio>/
├── domain/            Reglas de negocio. No conoce Spring, JPA ni HTTP.
│   └── exceptions/
├── application/       Casos de uso.
│   ├── in/            Lo que el dominio ofrece: ManageXUseCase y sus comandos.
│   ├── out/           Lo que el dominio necesita: XRepositoryPort.
│   └── XService       Implementa el caso de uso usando el puerto.
└── infrastructure/    Todo lo que toca el exterior.
    ├── web/           Controlador REST y sus DTO.
    ├── persistence/   Adaptador JPA: entidad, repositorio y traducción de errores de la base.
    └── config/        Declara los beans.
```

La dependencia va siempre hacia adentro: `infrastructure` conoce a `application`, `application` conoce a `domain`, y `domain` no conoce a nadie.
`scripts/validar.sh` de cada API lo comprueba.

Un dominio nuevo se escribe en este orden: **base de datos** (si falta algo, se cambia primero en [`../database`](../database)), dominio, casos de uso con repositorio en memoria en las pruebas, y al final la infraestructura.
La seguridad por organización la da la base (RLS); la API declara quién actúa en cada transacción.

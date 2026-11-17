-- Crea la base compartida de identidad, VACÍA.
-- Lo ejecuta el contenedor al arrancar por primera vez (docker-compose lo monta
-- como /docker-entrypoint-initdb.d/00_central.sql). Después corren 01_ddl.sql
-- y 02_rls.sql, que son la base de negocio serlogin_erp.
--
-- La estructura de CENTRAL no se carga aquí: la construyen las migraciones numeradas (db/central/migraciones),
-- para que la base sepa qué versión tiene y se pueda actualizar o revertir. Después de levantar el contenedor:
--   npm run migrar:central       (crea la estructura: V001, V002...)
--   npm run seed:central         (datos iniciales: una sola vez)
CREATE DATABASE serlogin_central;
\connect serlogin_erp

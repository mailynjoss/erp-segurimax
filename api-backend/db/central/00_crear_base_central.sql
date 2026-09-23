-- Crea la base compartida de identidad y carga su estructura.
-- Lo ejecuta el contenedor al arrancar por primera vez (docker-compose lo monta
-- como /docker-entrypoint-initdb.d/00_central.sql). Después corren 01_ddl.sql
-- y 02_rls.sql, que son la base de negocio serlogin_erp.
CREATE DATABASE serlogin_central;
\connect serlogin_central
\i /docker-entrypoint-initdb.d/central/ddl_central.sql
\i /docker-entrypoint-initdb.d/central/rls_central.sql
\connect serlogin_erp

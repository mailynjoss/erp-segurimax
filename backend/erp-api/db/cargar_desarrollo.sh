#!/usr/bin/env bash
# Crea desde cero las dos bases de DESARROLLO de erp-api en un PostgreSQL 16 ya levantado y les carga
# estructura, migraciones, seeds y datos inventados. BORRA serlogin_erp y serlogin_central si existen.
#
#   PGHOST=127.0.0.1 PGPORT=5432 PGUSER=postgres ./db/cargar_desarrollo.sh
#
# Deja: rol serlogin_app (clave serlogin_app_local) y central_api (clave central_api_local), usuarios
# *@desarrollo.test con la clave Desarrollo-2026 y el cliente OAuth "serlogin-erp-desarrollo" público.
set -euo pipefail
AQUI="$(cd "$(dirname "$0")" && pwd)"
DB="$AQUI/../../../database"
P="psql -v ON_ERROR_STOP=1 -q"

$P -d postgres -c "DROP DATABASE IF EXISTS serlogin_erp" -c "DROP DATABASE IF EXISTS serlogin_central"
$P -d postgres -c "CREATE DATABASE serlogin_central" -c "CREATE DATABASE serlogin_erp"

echo "== serlogin_central"
for f in "$DB"/central/migraciones/V*.sql; do $P -1 -d serlogin_central -f "$f" >/dev/null; done
$P -d serlogin_central -f "$DB/central/seeds/001_central.seed.sql" >/dev/null
$P -d serlogin_central -f "$AQUI/desarrollo_central.sql" >/dev/null
$P -d serlogin_central -c "ALTER ROLE central_api PASSWORD 'central_api_local'"

echo "== serlogin_erp"
$P -d serlogin_erp -f "$DB/erp/ddl_completo.sql" >/dev/null 2>&1
$P -d serlogin_erp -f "$DB/erp/rls.sql" >/dev/null 2>&1
$P -d serlogin_erp -c "ALTER ROLE serlogin_app PASSWORD 'serlogin_app_local'"

echo "== réplica registry (mismos ids que central) y datos de negocio inventados"
# Las organizaciones y los usuarios se copian de central; en la API esto lo hace el login (ítem 1.7).
psql -At -d serlogin_central -c "SELECT format('INSERT INTO registry.organizacion (org_id, slug, nombre, tipo, estado) VALUES (%s, %L, %L, %L, %L);', org_id, slug, nombre, tipo, estado) FROM central.organizacion ORDER BY org_id" > /tmp/registry_$$.sql
psql -At -d serlogin_central -c "SELECT format('INSERT INTO registry.usuario (usuario_id, org_id, nombres, email, estado) VALUES (%s, %s, %L, %L, %L);', u.usuario_id, u.org_id, p.nombres, p.email, u.estado) FROM central.usuario u JOIN central.persona p USING (persona_id) ORDER BY usuario_id" >> /tmp/registry_$$.sql
$P -d serlogin_erp -f /tmp/registry_$$.sql >/dev/null
rm -f /tmp/registry_$$.sql
$P -d serlogin_erp -f "$AQUI/desarrollo_erp.sql" >/dev/null
echo "Listo."

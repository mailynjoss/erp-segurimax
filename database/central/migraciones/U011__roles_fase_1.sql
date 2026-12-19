-- U011 — Reversa de V011. Falla si algún usuario tiene asignado uno de estos roles: primero hay que quitárselo.
DELETE FROM central.rol_permiso
WHERE rol_id IN (SELECT rol_id FROM central.rol
                 WHERE (nombre = 'Oficial de monitoreo' AND org_id = (SELECT org_id FROM central.organizacion WHERE slug = 'serlogin'))
                    OR (nombre IN ('Técnico', 'Vendedor') AND org_id IS NULL));
DELETE FROM central.rol
WHERE (nombre = 'Oficial de monitoreo' AND org_id = (SELECT org_id FROM central.organizacion WHERE slug = 'serlogin'))
   OR (nombre IN ('Técnico', 'Vendedor') AND org_id IS NULL);

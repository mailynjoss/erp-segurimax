-- U011 — Reversa de V011. Falla si algún usuario tiene asignado uno de estos roles: primero hay que quitárselo.
DELETE FROM central.rol_permiso
WHERE rol_id IN (SELECT r.rol_id FROM central.rol r JOIN central.organizacion o ON o.org_id = r.org_id AND o.slug = 'serlogin'
                 WHERE r.nombre IN ('Oficial de monitoreo', 'Técnico', 'Vendedor'));
DELETE FROM central.rol
WHERE nombre IN ('Oficial de monitoreo', 'Técnico', 'Vendedor')
  AND org_id = (SELECT org_id FROM central.organizacion WHERE slug = 'serlogin');

-- U010 — Reversa de V010. Falla si algún usuario ya tiene asignado Solo lectura o Editor: primero hay que quitárselo.
DELETE FROM central.rol_permiso
WHERE rol_id IN (SELECT rol_id FROM central.rol WHERE org_id IS NULL AND nombre IN ('Solo lectura', 'Editor'))
   OR permiso_id IN (SELECT permiso_id FROM central.permiso
                     WHERE codigo IN ('flota.cooperativas:leer', 'flota.cooperativas:crear', 'flota.cooperativas:actualizar',
                                      'flota.agencias:leer', 'flota.agencias:crear', 'flota.agencias:actualizar',
                                      'flota.traslados:leer', 'flota.traslados:crear', 'flota.vehiculos:eliminar'));
DELETE FROM central.rol WHERE org_id IS NULL AND nombre IN ('Solo lectura', 'Editor');
DELETE FROM central.permiso
WHERE codigo IN ('flota.cooperativas:leer', 'flota.cooperativas:crear', 'flota.cooperativas:actualizar',
                 'flota.agencias:leer', 'flota.agencias:crear', 'flota.agencias:actualizar',
                 'flota.traslados:leer', 'flota.traslados:crear', 'flota.vehiculos:eliminar');
DELETE FROM central.accion
WHERE modulo_id IN (SELECT modulo_id FROM central.modulo WHERE codigo IN ('flota.cooperativas', 'flota.agencias', 'flota.traslados'))
   OR (codigo = 'eliminar' AND modulo_id = (SELECT modulo_id FROM central.modulo WHERE codigo = 'flota.vehiculos'));
DELETE FROM central.modulo WHERE codigo IN ('flota.cooperativas', 'flota.agencias', 'flota.traslados');

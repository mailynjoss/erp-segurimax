-- Reversa de V006: quita el segundo factor y sus códigos de respaldo (se pierden). Las personas dejan de tener segundo factor.
DROP VIEW central.v_revision_accesos;
CREATE VIEW central.v_revision_accesos WITH (security_invoker = true) AS
SELECT u.usuario_id, u.org_id, p.email, p.nombres, u.estado,
       (SELECT array_agg(r.nombre ORDER BY r.nombre) FROM central.usuario_rol ur JOIN central.rol r ON r.rol_id = ur.rol_id
         WHERE ur.usuario_id = u.usuario_id AND ur.vigente_desde <= now() AND coalesce(ur.vigente_hasta, 'infinity') > now()) AS roles,
       l.ultimo_ingreso,
       CURRENT_DATE - l.ultimo_ingreso::date AS dias_sin_ingresar
FROM central.usuario u
JOIN central.persona p ON p.persona_id = u.persona_id
LEFT JOIN LATERAL (SELECT max(e.creado_en) AS ultimo_ingreso FROM central.usuario_evento e
                    WHERE e.usuario_id = u.usuario_id AND e.tipo = 'login') l ON TRUE
WHERE u.deleted_at IS NULL;
DROP FUNCTION app.mfa_activa(bigint);
DROP TABLE central.mfa_codigo_recuperacion;
DROP TABLE central.factor_mfa;
UPDATE central.usuario_evento SET tipo = 'otro' WHERE tipo IN ('mfa_activado', 'mfa_desactivado');
DELETE FROM central.cat_tipo_evento WHERE codigo IN ('mfa_activado', 'mfa_desactivado');

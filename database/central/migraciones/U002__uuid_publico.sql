-- Reversa de V002: quita el uuid público. Las referencias externas que lo usen dejan de resolverse.
ALTER TABLE central.organizacion DROP CONSTRAINT uq_organizacion_uuid, DROP COLUMN uuid;
ALTER TABLE central.persona DROP CONSTRAINT uq_persona_uuid, DROP COLUMN uuid;
ALTER TABLE central.usuario DROP CONSTRAINT uq_usuario_uuid, DROP COLUMN uuid;
ALTER TABLE central.aplicacion DROP CONSTRAINT uq_aplicacion_uuid, DROP COLUMN uuid;
ALTER TABLE central.rol DROP CONSTRAINT uq_rol_uuid, DROP COLUMN uuid;

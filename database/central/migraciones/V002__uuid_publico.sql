-- V002 — Identificador público (uuid) en organizacion, persona, usuario, aplicacion y rol.
-- La API expone el uuid; el número secuencial queda interno. Cada fila existente recibe el suyo.
ALTER TABLE central.organizacion ADD COLUMN uuid UUID NOT NULL DEFAULT gen_random_uuid(), ADD CONSTRAINT uq_organizacion_uuid UNIQUE (uuid);
ALTER TABLE central.persona ADD COLUMN uuid UUID NOT NULL DEFAULT gen_random_uuid(), ADD CONSTRAINT uq_persona_uuid UNIQUE (uuid);
ALTER TABLE central.usuario ADD COLUMN uuid UUID NOT NULL DEFAULT gen_random_uuid(), ADD CONSTRAINT uq_usuario_uuid UNIQUE (uuid);
ALTER TABLE central.aplicacion ADD COLUMN uuid UUID NOT NULL DEFAULT gen_random_uuid(), ADD CONSTRAINT uq_aplicacion_uuid UNIQUE (uuid);
ALTER TABLE central.rol ADD COLUMN uuid UUID NOT NULL DEFAULT gen_random_uuid(), ADD CONSTRAINT uq_rol_uuid UNIQUE (uuid);

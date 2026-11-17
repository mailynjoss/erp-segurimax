-- Reversa de V004: la bitácora vuelve a aceptar cualquier texto como tipo y a escribirse con INSERT directo.
DROP FUNCTION app.evento_registrar(text, bigint, bigint, text, inet, text, text);
GRANT INSERT ON central.usuario_evento TO central_api;
DROP INDEX central.ix_usuario_evento_tipo;   -- el de app_id desaparece con su columna
ALTER TABLE central.usuario_evento DROP CONSTRAINT usuario_evento_tipo_fkey, DROP COLUMN app_id, DROP COLUMN sesion_id;
DROP TABLE central.cat_tipo_evento;

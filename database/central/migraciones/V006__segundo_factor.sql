-- V006 — Segundo factor de autenticación (TOTP).
--   * factor_mfa: el secreto cifrado por la API, sin confirmar hasta que la persona demuestra un código; un solo factor activo por persona;
--     ultimo_paso evita reusar un código.
--   * mfa_codigo_recuperacion: códigos de respaldo de un solo uso (solo su huella).
--   * app.mfa_activa y la columna mfa_activo de v_revision_accesos: quién tiene segundo factor.
--   * eventos de bitácora nuevos: mfa_activado y mfa_desactivado.
--   * solo la propia persona o la plataforma ven y cambian su factor (seguridad por fila).
-- Segundo factor de autenticación (TOTP, el código de 6 dígitos de una aplicación del celular). El secreto se guarda CIFRADO por la
-- API con una clave que no está en la base. Un factor nace sin confirmar y se confirma cuando la persona demuestra un código correcto.
-- Solo la propia persona (o la plataforma, para ayudarla a recuperarlo) lo ve y lo cambia; el rol de la API trabaja bajo ese contexto.
CREATE TABLE central.factor_mfa (
    factor_id       BIGSERIAL PRIMARY KEY,
    persona_id      BIGINT NOT NULL REFERENCES central.persona(persona_id),
    tipo            TEXT   NOT NULL DEFAULT 'totp' CONSTRAINT ck_factor_mfa_tipo CHECK (tipo IN ('totp')),
    nombre          TEXT   NOT NULL DEFAULT 'Aplicación de autenticación',
    secreto_cifrado TEXT   NOT NULL,
    confirmado_en   TIMESTAMPTZ,   -- vacío = todavía no demostró tenerlo: no cuenta como segundo factor
    ultimo_paso     BIGINT,        -- el último intervalo de 30 s aceptado: un código ya usado no sirve otra vez (UPDATE ... WHERE ultimo_paso < paso)
    activo          BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- un solo factor activo por persona
CREATE UNIQUE INDEX uq_factor_mfa_activo ON central.factor_mfa(persona_id) WHERE activo;
CREATE TRIGGER set_updated_at BEFORE UPDATE ON central.factor_mfa
    FOR EACH ROW EXECUTE FUNCTION public.trg_set_updated_at();

-- Códigos de respaldo de un solo uso, por si la persona pierde el celular. Solo se guarda su huella.
CREATE TABLE central.mfa_codigo_recuperacion (
    codigo_id   BIGSERIAL PRIMARY KEY,
    persona_id  BIGINT NOT NULL REFERENCES central.persona(persona_id),
    codigo_hash TEXT   NOT NULL,
    usado_en    TIMESTAMPTZ,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_mfa_recuperacion UNIQUE (persona_id, codigo_hash)
);

-- ¿Tiene la persona un segundo factor activo y confirmado? Función de la base (definer) para que la revisión de accesos pueda mostrarlo
-- sin dar a los administradores de una organización el secreto de nadie.
CREATE OR REPLACE FUNCTION app.mfa_activa(p_persona_id bigint) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
  SELECT EXISTS (SELECT 1 FROM central.factor_mfa WHERE persona_id = p_persona_id AND activo AND confirmado_en IS NOT NULL)
$$;

INSERT INTO central.cat_tipo_evento (codigo, nombre, orden) VALUES ('mfa_activado', 'Segundo factor activado', 10), ('mfa_desactivado', 'Segundo factor desactivado', 11);

ALTER TABLE central.factor_mfa ENABLE ROW LEVEL SECURITY;
ALTER TABLE central.factor_mfa FORCE ROW LEVEL SECURITY;
ALTER TABLE central.mfa_codigo_recuperacion ENABLE ROW LEVEL SECURITY;
ALTER TABLE central.mfa_codigo_recuperacion FORCE ROW LEVEL SECURITY;
-- El segundo factor y sus códigos de respaldo: solo la propia persona o la plataforma, como la contraseña.
CREATE POLICY propia_o_plataforma ON central.factor_mfa FOR ALL
  USING      ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()))
  WITH CHECK ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()));
CREATE POLICY propia_o_plataforma ON central.mfa_codigo_recuperacion FOR ALL
  USING      ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()))
  WITH CHECK ((SELECT app.es_plataforma()) OR persona_id = (SELECT x.persona_id FROM central.usuario x WHERE x.usuario_id = app.usuario_actual()));
CREATE TRIGGER auditar AFTER INSERT OR UPDATE OR DELETE ON central.factor_mfa
    FOR EACH ROW EXECUTE FUNCTION central.trg_auditar('factor_id');

CREATE OR REPLACE VIEW central.v_revision_accesos WITH (security_invoker = true) AS
SELECT u.usuario_id, u.org_id, p.email, p.nombres, u.estado,
       (SELECT array_agg(r.nombre ORDER BY r.nombre) FROM central.usuario_rol ur JOIN central.rol r ON r.rol_id = ur.rol_id
         WHERE ur.usuario_id = u.usuario_id AND ur.vigente_desde <= now() AND coalesce(ur.vigente_hasta, 'infinity') > now()) AS roles,
       l.ultimo_ingreso,
       CURRENT_DATE - l.ultimo_ingreso::date AS dias_sin_ingresar,
       app.mfa_activa(u.persona_id) AS mfa_activo
FROM central.usuario u
JOIN central.persona p ON p.persona_id = u.persona_id
LEFT JOIN LATERAL (SELECT max(e.creado_en) AS ultimo_ingreso FROM central.usuario_evento e
                    WHERE e.usuario_id = u.usuario_id AND e.tipo = 'login') l ON TRUE
WHERE u.deleted_at IS NULL;

REVOKE ALL ON FUNCTION app.mfa_activa(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app.mfa_activa(bigint) TO central_api;

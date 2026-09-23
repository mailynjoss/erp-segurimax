/* Anotaciones del plano de la base CENTRAL (serlogin_central).
   El catálogo de PostgreSQL da la estructura (tipos, NOT NULL, únicos, FK);
   esto da el porqué. Lo que no está aquí sale de la base tal cual.

   note : qué guarda la tabla y qué decisión la explica. Una o dos frases.
   cols : solo las columnas cuya razón de ser no se deduce del nombre. */

module.exports = {

/* ── CENTRAL ──────────────────────────────────────────────────────── */

'central.organizacion': {
  note: 'La organización dueña de los datos: SERLOGIN (la plataforma), SEGURIMAX o cada cooperativa cliente. Se replica sin FK real en el esquema registry de cada base de negocio.',
  cols: {
    tipo: "serlogin = la plataforma, ve todo. segurimax y cliente = cada organización normal.",
    deleted_at: 'Dar de baja libera el slug y el RUC para poder reusarlos.',
  }},
'central.usuario': {
  note: 'Personas que entran al sistema. La contraseña vive aparte en credencial. Se replica mínimamente en registry.usuario de cada base de negocio.',
  cols: { empleado_id: 'Gancho hacia RRHH; no hay FK porque ese sistema no vive aquí.' }},
'central.credencial': {
  note: 'La contraseña de un usuario, separada de la fila de usuario para poder auditar el resto sin tocar el secreto.',
  cols: { hash_password: 'Nunca texto plano; se excluye a mano de la auditoría automática.' }},
'central.modulo': {
  note: 'Catálogo de módulos del sistema (inventario, flota, incidentes...). comercial.plan_modulo, en la base de negocio, guarda el código en texto porque no puede tener FK hacia aquí.' },
'central.accion': {
  note: 'Verbos posibles dentro de un módulo (crear, leer, aprobar...).' },
'central.permiso': {
  note: 'La combinación módulo + acción que se puede otorgar a un rol.' },
'central.rol': {
  note: 'Conjunto de permisos con nombre. org_id NULL = rol global (lo ve y asigna cualquier organización); con org_id, es un rol propio de esa organización.' },
'central.rol_permiso': {
  note: 'Qué permisos trae cada rol.' },
'central.usuario_rol': {
  note: 'Qué roles tiene cada usuario. Un usuario puede tener varios.' },
'central.dispositivo': {
  note: 'Tokens push por dispositivo, para mandar notificaciones. Un usuario puede tener varios (celular, tablet, web).' },
'central.parametro_config': {
  note: 'Parámetros de configuración clave/valor. org_id NULL = valor por defecto de la plataforma; con org_id, lo pisa para esa organización.',
  cols: { tipo_valor: 'Cómo interpretar "valor" (siempre texto en la columna): string, int, decimal, bool o json.' }},
'central.usuario_evento': {
  note: 'Bitácora de sesión: logins, logouts, intentos fallidos. Se inserta incluso antes de saber si el login fue válido (por eso usuario_id es opcional).' },
'central.audit_log': {
  note: 'Auditoría de identidad: quién creó o cambió organizaciones, usuarios, roles y permisos. La escribe central.trg_auditar con el antes y el después en JSONB, sin secretos. La auditoría del negocio (compras, órdenes, vehículos...) está en comun.audit_log de cada base de negocio.',
  cols: {
    entidad: 'Esquema y tabla afectada, en texto. Sin FK: debe poder auditar incluso lo que ya se borró.',
    datos_antes: 'Fila completa antes del cambio, sin secretos. JSONB para no atarse a las columnas de cada tabla.',
  }},

/* ── OAUTH ────────────────────────────────────────────────────────── */

'oauth.credencial_cliente': {
  note: 'Credenciales del cliente OAuth2 (la app que consume la API: frontend web, app móvil...), no del usuario. client_secret_hash guarda el hash, nunca el secreto en texto plano.' },
'oauth.refresh_token': {
  note: 'Una fila = una sesión activa (usuario + cliente + dispositivo). valor_hash guarda el hash del token. Se revoca en logout; expira sola según expira_en.' },
'oauth.token_revocado': {
  note: 'Lista negra de access_tokens (JWT) invalidados antes de su expiración natural (logout forzado, bloqueo de cuenta), identificados por el claim "jti". El access_token normal no se consulta contra la base.' },

};

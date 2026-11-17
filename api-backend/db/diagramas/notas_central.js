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
    uuid: 'Identificador público: es el que ve la API en lugar del número secuencial, para que no se puedan adivinar registros. No se cambia.',
    tipo: "serlogin = la plataforma, ve todo. segurimax y cliente = cada organización normal.",
    deleted_at: 'Dar de baja libera el slug y el RUC para poder reusarlos.',
  }},
'central.persona': {
  note: 'La persona real, única en todo el sistema: se identifica por documento y por correo y tiene una sola contraseña. Sus cuentas en cada organización son filas de usuario. Cambiar sus datos afecta a todas sus organizaciones, por eso solo lo hace la plataforma o la propia persona. No se borra: se da de baja.',
  cols: { uuid: 'Identificador público (el que ve la API). No se cambia.', email_verificado_en: 'Cuándo se comprobó que el correo es de la persona (con un enlace de un solo uso). Se borra si cambia el correo.', email: 'Único entre las personas activas. Con él inicia sesión; si tiene cuentas en varias organizaciones, la API le pregunta a cuál entra.' }},
'central.usuario': {
  note: 'Una cuenta = una persona en una organización. Una persona puede tener cuentas en varias organizaciones, con roles distintos en cada una. Se replica mínimamente en registry.usuario de cada base de negocio con este mismo usuario_id.',
  cols: {
    uuid: 'Identificador público de la cuenta (el que ve la API, por ejemplo como sujeto del token). No se cambia.',
    empleado_id: 'Gancho hacia RRHH; no hay FK porque ese sistema no vive aquí.',
    tokens_validos_desde: 'Las aplicaciones rechazan los tokens emitidos antes de esta fecha. Avanza sola cuando la cuenta deja de estar activa (baja de un empleado) y de paso se revocan sus refresh tokens.',
  }},
'central.credencial': {
  note: 'Una contraseña por persona (solo su huella), válida en todas sus cuentas. La ve y la cambia solo la propia persona o la plataforma. ' + 'Va separada de la persona para poder auditar el resto sin tocar el secreto.',
  cols: {
    hash_password: 'Nunca texto plano; se excluye de la auditoría automática. Cámbiala solo con app.clave_cambiar.',
    cambiada_en: 'Cuándo se cambió por última vez.',
    debe_cambiar: 'Verdadero = la persona debe cambiarla al entrar (contraseña temporal o de invitación). El administrador del seed nace así.',
    intentos_fallidos: 'Intentos de contraseña fallidos seguidos. Al llegar al máximo (login_intentos_max) se bloquea. Los maneja app.login_fallido; un ingreso correcto lo borra.',
    bloqueada_hasta: 'Hasta cuándo no se acepta la contraseña, por demasiados intentos. Vencido, un fallo nuevo empieza la cuenta de cero. La API no modifica esta tabla directo: usa las funciones.',
  }},
'central.credencial_historial': {
  note: 'Las contraseñas anteriores de cada persona (solo su huella), para que no se repitan: al cambiarla la API compara la nueva con las últimas (app.clave_historial). Nadie la lee directo: solo las funciones de CENTRAL.' },
'central.token_accion': {
  note: 'Enlaces de un solo uso que se mandan por correo: recuperar la contraseña, verificar el correo o invitar a una persona. Solo se guarda la huella del valor; vive pocas horas y uno nuevo del mismo tipo anula el anterior. Se crean y se usan con app.token_accion_crear y app.token_accion_canjear.',
  cols: {
    email_destino: 'El correo al que se mandó. Si la persona lo cambia después, el enlace viejo ya no verifica el correo nuevo.',
    usado_en: 'Cuándo se usó o se anuló. Con fecha, ya no sirve.',
  }},
'central.cat_tipo_token_accion': {
  note: 'Tipos de enlace de un solo uso: recuperación de contraseña, verificación de correo e invitación.' },
'central.factor_mfa': {
  note: 'El segundo factor de una persona (TOTP: el código de 6 dígitos de una aplicación del celular). El secreto se guarda cifrado por la API. Nace sin confirmar y cuenta como segundo factor solo cuando la persona demuestra un código correcto. Un solo factor activo por persona. Lo ven y lo cambian solo la propia persona o la plataforma.',
  cols: {
    secreto_cifrado: 'El secreto del TOTP, cifrado por la API con una clave que no está en la base. No se guarda en la auditoría.',
    confirmado_en: 'Cuándo la persona demostró tener el factor. Vacío = todavía no cuenta.',
    ultimo_paso: 'El último intervalo de 30 segundos aceptado: un código ya usado no sirve otra vez (UPDATE ... WHERE ultimo_paso < paso).',
  }},
'central.mfa_codigo_recuperacion': {
  note: 'Códigos de respaldo de un solo uso, por si la persona pierde el celular. Solo se guarda su huella; cada uno se gasta una vez.' },
'central.aplicacion': {
  note: 'Catálogo de aplicaciones de la plataforma (ERP, GPS, app móvil, procesos por lotes...), cada una descrita con su tipo, responsable, criticidad y estado. Es única; sus credenciales OAuth (una por entorno) están en oauth.credencial_cliente y sus módulos cuelgan de ella. No se borra: la baja es el estado «baja», que corta de una vez todos sus accesos. Solo la plataforma la ve y la escribe.',
  cols: {
    uuid: 'Identificador público de la aplicación (el que ve la API). No se cambia.',
    area_responsable: 'Área de SERLOGIN dueña de la aplicación; a ella se dirigen el soporte y las revisiones de acceso.',
    contacto_tecnico: 'Correo de la persona a quien llamar cuando la aplicación falla o se sospecha un acceso indebido.',
    criticidad: 'Alta, media o baja. Ordena el soporte y las revisiones: se revisan primero las de criticidad alta (cat_criticidad.orden).',
    version_minima_id: 'Desde qué versión se soporta la aplicación. Quien use una menor debe (o conviene que) actualice, según actualizacion_obligatoria.',
    actualizacion_obligatoria: 'Si es verdadero, quien tenga una versión menor que la mínima no puede seguir usando la aplicación hasta actualizar. Exige haber fijado una versión mínima.',
    estado: 'En desarrollo, en producción, en retiro o dada de baja. Pasar a «baja» es definitivo: revoca las credenciales de todos sus entornos y con ellas sus refresh tokens, y la aplicación no se reactiva (se registra otra).',
  }},
'central.aplicacion_version': {
  note: 'Cada versión publicada de una aplicación (2.4.1 = mayor.menor.parche). El estado dice qué hacer con quien la usa: vigente (sigue), obsoleta (funciona, conviene actualizar) o bloqueada (no debe usarse). No se borra: se bloquea. Solo la plataforma la ve; la API pregunta con app.version_evaluar.',
  cols: {
    version: 'El texto 2.4.1, armado solo a partir de mayor, menor y parche.',
    estado: 'Vigente, obsoleta o bloqueada (cat_estado_version).',
    publicada_en: 'Cuándo se publicó la versión.',
  }},
'central.catalogo_version': {
  note: 'Cada versión del catálogo de permisos de una aplicación: un número y la fecha en que se publicó. Qué permisos tenía cada versión sale de la vigencia de los permisos (v_catalogo_permiso); comparando dos versiones se ve qué cambió y cuándo.' },
'central.cat_estado_version': {
  note: 'Estados de una versión de aplicación: vigente, obsoleta y bloqueada.' },
'central.cat_tipo_aplicacion': {
  note: 'Tipos de aplicación: web, móvil, escritorio, API o servicio, proceso por lotes. Catálogo paramétrico: agregar un tipo es insertar una fila, no cambiar la estructura.' },
'central.cat_criticidad': {
  note: 'Criticidad de una aplicación: alta, media o baja.',
  cols: { orden: '1 = la que se atiende y se revisa primero.' }},
'central.cat_estado_aplicacion': {
  note: 'Ciclo de vida de una aplicación: en desarrollo, en producción, en retiro, dada de baja.' },
'central.cat_entorno': {
  note: 'Entornos en los que corre una aplicación: desarrollo, pruebas y producción. Cada uno tiene su propia credencial OAuth.' },
'central.modulo': {
  note: 'Catálogo de módulos de cada aplicación, en dos niveles: el módulo (inventario, flota...) y sus submódulos (inventario.compras, flota.vehiculos...). Los permisos se piden sobre el nivel fino: un módulo con submódulos solo los agrupa, y uno sin submódulos (reportes) tiene permisos directos. Es el mismo en todos sus entornos. comercial.plan_modulo, en la base de negocio, guarda el código del módulo en texto porque no puede tener FK hacia aquí.',
  cols: {
    app_id: 'La aplicación dueña de este módulo: al emitir un token para una credencial de esa aplicación solo se incluyen los permisos de sus módulos.',
    modulo_padre_id: 'Vacío = módulo. Con valor = submódulo de ese módulo, que debe ser de la misma aplicación. Solo dos niveles: un submódulo no tiene submódulos.',
    codigo: 'Módulo: inventario. Submódulo: inventario.compras (el código del módulo, un punto y el del submódulo). No se cambia: forma parte del código de sus permisos.',
  }},
'central.accion': {
  note: 'Verbos posibles dentro de un módulo (crear, leer, aprobar...).' },
'central.permiso': {
  note: 'La combinación módulo + acción que se puede otorgar a un rol. Su código es un contrato estable con las aplicaciones: no se cambia. Una clave foránea compuesta (módulo, acción) obliga a que la acción pertenezca al módulo.',
  cols: {
    codigo: 'módulo:acción, por ejemplo inventario.compras:leer. Único y fijo: cada app decide qué hace con él.',
    descripcion: 'Qué permite, en palabras claras. Obligatoria: es el catálogo documentado que se revisa en las auditorías de accesos.',
    app_id: 'La aplicación del permiso: es la de su módulo y la pone la base, no quien lo crea.',
    vigente_hasta: 'Vacío = el permiso sigue existiendo. Con fecha, se retiró: deja de dar acceso y no sale en las versiones del catálogo posteriores. El permiso no se borra.',
  }},
'central.rol': {
  note: 'Conjunto de permisos con nombre, siempre de UNA aplicación (aplicación → rol → permiso): solo puede reunir permisos de esa aplicación. org_id NULL = rol global de la aplicación (lo ve y asigna cualquier organización); con org_id, es un rol propio de esa organización. Se desactiva con activo; no se borra.',
  cols: {
    uuid: 'Identificador público del rol (el que ve la API). No se cambia.',
    app_id: 'La aplicación a la que pertenece el rol. Un nombre de rol puede repetirse en otra aplicación de la misma organización.',
  }},
'central.rol_permiso': {
  note: 'Qué permisos trae cada rol. No se borra: quitar un permiso es ponerle fecha a vigente_hasta, y así queda el historial (v_permiso_historial).',
  cols: {
    app_id: 'La aplicación del rol y del permiso: tiene que ser la misma, y la base lo exige (claves foráneas compuestas). La API no puede cambiarla.',
    vigente_hasta: 'Vacío = sigue vigente. Con fecha, el permiso dejó de ser del rol desde ese momento.',
    otorgado_por: 'Quién hizo la asignación: el usuario de la petición. Vacío en seeds y migraciones.',
  }},
'central.usuario_rol': {
  note: 'Qué roles tiene cada usuario; un usuario puede tener varios. Es la asignación que da el acceso. No se borra: quitar un rol es ponerle fecha a vigente_hasta, y así se puede saber qué acceso había en cualquier fecha (v_permiso_historial).',
  cols: {
    vigente_desde: 'Desde cuándo vale. Puede ser futura: la asignación todavía no da permisos hasta esa fecha.',
    vigente_hasta: 'Vacío = sigue vigente. Con fecha, el usuario dejó de tener el rol desde ese momento. Es la única columna que la API puede modificar (no puede mover la asignación a otro usuario o rol ni cambiar quién la otorgó), y nadie se la pone a sus propios roles.',
    otorgado_por: 'Quién hizo la asignación: el usuario de la petición. Vacío en seeds y migraciones.',
  }},
'central.dispositivo': {
  note: 'Tokens push por dispositivo, para mandar notificaciones. Un usuario puede tener varios (celular, tablet, web).' },
'central.parametro_config': {
  note: 'Parámetros de configuración clave/valor. org_id NULL = valor por defecto de la plataforma; con org_id, lo pisa para esa organización, pero nunca fuera de los límites de seguridad: token de acceso de 5 a 15 minutos, refresh token de 1 a 90 días y caché de permisos de 0 a 300 segundos.',
  cols: { tipo_valor: 'Cómo interpretar "valor" (siempre texto en la columna): string, int, decimal, bool o json.' }},
'central.usuario_evento': {
  note: 'Bitácora de sesión: inicios y cierres de sesión, intentos fallidos, bloqueos y cambios de contraseña. Lo escribe el servicio de autenticación de CENTRAL; es el registro que se audita y que alimenta la revisión de accesos. Se escribe solo con app.evento_registrar (la API no inserta directo), que impide registrar eventos de usuarios de otra organización. usuario_id es opcional: un intento fallido de alguien no identificado también se anota.',
  cols: {
    tipo: 'Qué ocurrió, de la lista cerrada cat_tipo_evento (login, login_fallido, logout, renovacion, cambio_clave, bloqueo, desbloqueo, mfa_fallido, otro).',
    app_id: 'En qué aplicación ocurrió el evento.',
    sesion_id: 'La sesión de inicio de sesión (oauth.sesion), para relacionar los eventos de una misma sesión. Vacío en un intento fallido.',
  }},
'central.cat_tipo_evento': {
  note: 'Lista cerrada de tipos de evento de sesión. Agregar un tipo es insertar una fila (solo la plataforma).' },
'central.audit_log': {
  note: 'Auditoría de identidad: quién creó o cambió organizaciones, usuarios, roles y permisos. La escribe central.trg_auditar con el antes y el después en JSONB, sin secretos. La auditoría del negocio (compras, órdenes, vehículos...) está en comun.audit_log de cada base de negocio.',
  cols: {
    entidad: 'Esquema y tabla afectada, en texto. Sin FK: debe poder auditar incluso lo que ya se borró.',
    datos_antes: 'Fila completa antes del cambio, sin secretos. JSONB para no atarse a las columnas de cada tabla.',
  }},

/* ── OAUTH ────────────────────────────────────────────────────────── */

'oauth.credencial_cliente': {
  note: 'La credencial OAuth de una aplicación en un entorno (desarrollo, pruebas o producción), con su client_id. Cada entorno tiene la suya, con otro client_id, otro secreto y otras redirect_uri, así que lo que se filtra de uno no abre los demás. Solo recibe los permisos de los módulos de su aplicación. client_secret_hash guarda el hash, nunca el secreto. Alta y baja quedan en la auditoría.',
  cols: {
    entorno: 'En qué entorno vale esta credencial. Una aplicación tiene como máximo una por entorno.',
    confidencial: 'Verdadero = es un servidor y guarda un secreto. Falso = cliente público (app móvil, de escritorio): no tiene secreto y se protege con PKCE. Una cuenta de servicio es siempre confidencial.',
    version_desplegada_id: 'Qué versión de la aplicación está desplegada en este entorno. Debe ser de la misma aplicación.',
    redirect_uris: 'Las únicas direcciones a las que CENTRAL devuelve al usuario. Solo HTTPS, sin comodines ni fragmentos; se comparan exactas. No pueden repetirse entre los entornos de la misma aplicación.',
    tipo: 'aplicacion (usa personas: código de autorización y refresh) o servicio (sistema a sistema: solo client_credentials). No se mezclan.',
  }},
'oauth.refresh_token': {
  note: 'Una fila = un refresh token. Es rotativo: cada vez que se usa queda «usado» y entrega uno nuevo de la misma familia; si alguien presenta uno ya usado, se revoca la familia entera (posible robo). Solo se guarda la huella (valor_hash).',
  cols: {
    familia_id: 'Agrupa los refresh tokens que descienden de un mismo inicio de sesión: revocar la familia corta toda la cadena.',
    usado_en: 'Cuándo se canjeó por uno nuevo. Un token con esta fecha ya no sirve: presentarlo otra vez dispara la revocación de la familia.',
    reemplazado_por: 'El refresh token que lo sucedió.',
    sesion_id: 'La sesión de inicio de sesión de la que nació. Si esa sesión se cierra o vence, el refresh deja de rotar. Vacío en un cliente de servicio.',
  }},
'central.mapeo_usuario_legado': {
  note: 'Puente para migrar desde los sistemas anteriores: qué cuenta de cada sistema legado corresponde a qué usuario de CENTRAL. Las duplicadas apuntan al usuario que se conservó y las huérfanas (sin persona) no se migran. Solo la plataforma lo ve.',
  cols: { estado: 'pendiente (sin decidir), migrado, duplicado (apunta al usuario conservado) o huerfano (cuenta sin persona). Migrado y duplicado exigen usuario.' }},
'oauth.codigo_autorizacion': {
  note: 'Código de autorización OAuth: vive 10 minutos como máximo, se canjea una sola vez, solo con la redirect_uri idéntica a la del pedido y solo con el verificador PKCE que corresponde al challenge con que se pidió. Nace de una sesión de inicio de sesión. Solo se guarda su huella.',
  cols: {
    redirect_uri: 'Debe ser HTTPS y estar entre las registradas de la aplicación; el canje la compara exacta, sin normalizar.',
    usado_en: 'Cuándo se canjeó. Con fecha, ya no se puede usar.',
    code_challenge: 'PKCE: el SHA-256 del verificador (base64 para URL). Al canjear, la aplicación manda el verificador y CENTRAL comprueba que coincida: así un código robado no sirve sin él.',
    sesion_id: 'La sesión de inicio de sesión de la que nació el código; los refresh tokens que salgan de él quedan ligados a ella.',
  }},
'oauth.sesion': {
  note: 'La sesión de inicio de sesión (SSO): la persona entra una vez y todas las aplicaciones la comparten. Los códigos de autorización y los refresh tokens nacen de una sesión; cerrarla los invalida a todos. Dura sesion_horas (12 por defecto, máximo 30 días). Se busca por su identificador (el de la cookie) con app.sesion_buscar.',
  cols: {
    mfa_verificado_en: 'Cuándo pasó el segundo factor en esta sesión. Vacío = solo contraseña.',
    revocada_en: 'Cuándo se cerró (cierre de sesión, cambio de contraseña...). Con fecha, ya no vale.',
  }},
'oauth.clave_firma': {
  note: 'Las claves con que CENTRAL firma los tokens (JWT). Una sola está activa y firma; las retiradas siguen publicándose (JWKS) hasta que venzan los tokens que firmaron; las revocadas ya no se publican. La clave privada se guarda cifrada por la API. Nadie la toca directo: solo app.clave_firma_activa, app.clave_firma_publicas y app.clave_firma_rotar.',
  cols: {
    kid: 'El identificador que va en el encabezado del token y en el JWKS, para saber con qué clave verificar.',
    clave_privada_cifrada: 'Cifrada por la API con una clave que no está en la base. No se guarda en la auditoría.',
  }},
'oauth.token_revocado': {
  note: 'Lista negra de access_tokens (JWT) invalidados antes de su expiración natural (logout forzado, bloqueo de cuenta), identificados por el claim "jti". El access_token normal no se consulta contra la base.' },

};

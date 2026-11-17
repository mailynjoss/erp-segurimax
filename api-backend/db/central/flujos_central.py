# -*- coding: utf-8 -*-
"""Diagramas de flujo de la base CENTRAL (serlogin_central) -> docs/central/FLUJOS_CENTRAL.html y .pdf

    python db/central/flujos_central.py            HTML y PDF
    python db/central/flujos_central.py --sin-pdf  solo el HTML

Son carriles en SVG estático: persona o aplicación (azul), lo que hace la base (dorado),
decisión (rombo), rechazo (rojo) y resultado (verde). Cada flujo sale de ddl_central.sql y
rls_central.sql; si cambian las funciones o las políticas, revisa el texto de cada flujo.
El PDF usa Edge o Chrome sin ventana (A4 horizontal, una hoja por diagrama)."""
import html, io, os, subprocess, sys, tempfile, shutil, time

AQUI = os.path.dirname(os.path.abspath(__file__))
SALIDA = os.path.normpath(os.path.join(AQUI, "..", "..", "..", "docs", "central"))
LBL_W, COL_W, ROW_H = 120, 196, 122
NODE_W, DEC_W, DEC_H = 148, 176, 92
LH = 15


def esc(t):
    return html.escape(t, quote=False)


class Node:
    def __init__(self, id, lane, col, text, kind="act", row=0):
        self.id, self.lane, self.col, self.row, self.kind = id, lane, col, row, kind
        self.lines = text.split("\n")
        if kind == "dec":
            self.w, self.h = DEC_W, DEC_H
        else:
            self.w, self.h = NODE_W, max(50, 22 + LH * len(self.lines))


def render(fig_id, lanes, nodes, edges, ncols):
    tops, y = [], 6
    for _, rows in lanes:
        tops.append(y)
        y += rows * ROW_H
    H, W = y + 6, LBL_W + ncols * COL_W + 6
    N = {n.id: n for n in nodes}
    for n in nodes:
        n.cx = LBL_W + n.col * COL_W + COL_W / 2
        n.cy = tops[n.lane] + n.row * ROW_H + ROW_H / 2

    def anchor(n, side):
        return {"r": (n.cx + n.w / 2, n.cy), "l": (n.cx - n.w / 2, n.cy),
                "t": (n.cx, n.cy - n.h / 2), "b": (n.cx, n.cy + n.h / 2)}[side]

    out = ['<svg viewBox="0 0 %d %d" role="img" aria-label="{ARIA}" xmlns="http://www.w3.org/2000/svg">' % (W, H)]
    out.append('<defs>' + ''.join(
        '<marker id="%s%d" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" orient="auto">'
        '<path d="M0,0 L10,5 L0,10 z" class="%s"/></marker>' % (k, fig_id, c)
        for k, c in (("a", "mk"), ("b", "mkbad"), ("d", "mkdash"))) + '</defs>')
    for i, (name, rows) in enumerate(lanes):
        t, h = tops[i], rows * ROW_H
        out.append('<rect x="0" y="%s" width="%s" height="%s" class="lane-lbl"/>' % (t, LBL_W - 6, h))
        ls = name.split("\n")
        y0 = t + h / 2 - (len(ls) - 1) * LH / 2 + 4
        for k, l in enumerate(ls):
            out.append('<text x="%s" y="%s" text-anchor="middle" class="lane-txt">%s</text>' % ((LBL_W - 6) / 2, y0 + k * LH, esc(l)))
        out.append('<line x1="0" y1="%s" x2="%s" y2="%s" class="lane-sep"/>' % (t + h, W, t + h))
    labels = []
    for a, b, lab, o in edges:
        A, B = N[a], N[b]
        style = o.get("style") or ("bad" if B.kind == "rej" else "normal")
        route = o.get("route") or ("h" if abs(A.cy - B.cy) < 1 else ("v" if abs(A.cx - B.cx) < 1 else "hv"))
        if route == "h":
            p = [anchor(A, "r"), anchor(B, "l")] if B.cx > A.cx else [anchor(A, "l"), anchor(B, "r")]
        elif route == "v":
            p = [anchor(A, "b"), anchor(B, "t")] if B.cy > A.cy else [anchor(A, "t"), anchor(B, "b")]
        elif route == "hv":
            s = anchor(A, "r") if B.cx > A.cx else anchor(A, "l")
            e = anchor(B, "t") if B.cy > A.cy else anchor(B, "b")
            p = [s, (B.cx, A.cy), e]
        else:
            s = anchor(A, "b") if B.cy > A.cy else anchor(A, "t")
            e = anchor(B, "l") if B.cx > A.cx else anchor(B, "r")
            p = [s, (A.cx, B.cy), e]
        cls = {"normal": "e", "bad": "e ebad", "dash": "e edash"}[style]
        mk = {"normal": "a", "bad": "b", "dash": "d"}[style] + str(fig_id)
        out.append('<polyline points="%s" class="%s" marker-end="url(#%s)"/>' % (" ".join("%.1f,%.1f" % q for q in p), cls, mk))
        if lab:
            if route == "h":
                labels.append(((p[0][0] + p[1][0]) / 2, p[0][1] - 7, "middle", lab, style))
            elif route == "v":
                if o.get("side") == "l":
                    labels.append((p[0][0] - 8, (p[0][1] + p[1][1]) / 2 + 4, "end", lab, style))
                else:
                    labels.append((p[0][0] + 8, (p[0][1] + p[1][1]) / 2 + 4, "start", lab, style))
            elif route == "hv":
                if o.get("lp") == "last":
                    labels.append((p[2][0] + 8, (p[1][1] + p[2][1]) / 2 + 4, "start", lab, style))
                else:
                    labels.append((p[0][0] + 8, p[0][1] - 7, "start", lab, style))
    for n in nodes:
        k = n.kind
        if k == "dec":
            hw, hh = n.w / 2, n.h / 2
            out.append('<polygon points="%s,%s %s,%s %s,%s %s,%s" class="n n-dec"/>' % (
                n.cx, n.cy - hh, n.cx + hw, n.cy, n.cx, n.cy + hh, n.cx - hw, n.cy))
        else:
            out.append('<rect x="%s" y="%s" width="%s" height="%s" rx="8" class="n n-%s"/>' % (n.cx - n.w / 2, n.cy - n.h / 2, n.w, n.h, k))
        y0 = n.cy - (len(n.lines) - 1) * LH / 2 + 4
        for i, l in enumerate(n.lines):
            bold = " b" if (i == 0 and k in ("act", "base", "end")) else ""
            out.append('<text x="%s" y="%s" text-anchor="middle" class="t t-%s%s">%s</text>' % (n.cx, y0 + i * LH, k, bold, esc(l)))
    for x, y_, anc, lab, style in labels:
        out.append('<text x="%.1f" y="%.1f" text-anchor="%s" class="%s">%s</text>' % (x, y_, anc, "lbl lbad" if style == "bad" else "lbl", esc(lab)))
    out.append("</svg>")
    return "\n".join(out)


FIGS = []


def fig(id, num, titulo, claim, como, lanes, nodes, edges, ncols):
    svg = render(id, lanes, nodes, edges, ncols).replace("{ARIA}", html.escape(claim, quote=True))
    FIGS.append('<section class="fig" id="d%d"><h2><span class="num">%s</span> %s</h2><figure><div class="scroll">%s</div>'
                '<figcaption>%s</figcaption></figure><p class="como"><b>Cómo contarlo.</b> %s</p></section>'
                % (id, num, esc(titulo), svg, esc(claim), esc(como)))


# ── 0 · Contexto y aislamiento ────────────────────────────────────────
fig(0, "0", "Contexto de cada petición y aislamiento por organización",
    "Cada petición declara organización y usuario; con eso las políticas RLS deciden qué filas ve y escribe, y la organización de plataforma lo ve todo.",
    "Solo la API de CENTRAL (el rol central_api) se conecta a esta base; las demás aplicaciones nunca leen sus tablas: hablan con la API o con tokens. Cada petición abre su propia transacción y declara quién es y de qué organización. Sin esa declaración la base solo muestra los catálogos (módulos, acciones y permisos) y los roles globales. La organización de tipo serlogin es la plataforma y ve todo; las demás, solo lo suyo.",
    [("API de CENTRAL", 1), ("Base central", 2)],
    [Node("a1", 0, 0, "Abre la transacción\ny declara app.org_id\ny app.usuario_id"),
     Node("b1", 1, 1, "¿Declaró una\norganización?", "dec"),
     Node("r1", 1, 1, "Solo ve catálogos y\nroles globales", "base", row=1),
     Node("b2", 1, 2, "¿Es la plataforma\nSERLOGIN?", "dec"),
     Node("b3", 1, 3, "Ve y escribe todas\nlas organizaciones", "end"),
     Node("b4", 1, 2, "Solo ve y escribe\nlo de su organización", "end", row=1)],
    [("a1", "b1", "set_config", {}), ("b1", "b2", "sí", {}), ("b1", "r1", "no", {}),
     ("b2", "b3", "sí", {}), ("b2", "b4", "no", {})], 4)

# ── 1 · Login ─────────────────────────────────────────────────────────
fig(1, "1", "Inicio de sesión",
    "El login consulta una función especial antes de conocer la organización; la base solo entrega los datos de cuentas activas y el backend compara la contraseña.",
    "El login es lo único que se consulta antes de conocer la organización, por eso usa una función propia. Un usuario bloqueado, inactivo o dado de baja, o de una organización suspendida, no recibe fila. El correo identifica a una persona, única en todo el sistema; si tiene cuentas en varias organizaciones la función devuelve una fila por cada una y la API le pregunta a cuál quiere entrar. La contraseña se compara en la API de CENTRAL: la base solo guarda su huella. El token de acceso dura entre 5 y 15 minutos (la base no deja configurar otra cosa) y solo lleva los permisos de la aplicación que lo pidió.",
    [("Usuario", 1), ("API de CENTRAL", 1), ("Base central", 2)],
    [Node("u1", 0, 0, "Envía su correo\ny su contraseña"),
     Node("k1", 1, 1, "Busca por correo:\napp.login_buscar()"),
     Node("d1", 2, 2, "¿Cuenta y\norganización activas?", "dec"),
     Node("r1", 2, 2, "Rechaza: sin filas\n(bloqueado, inactivo\no dado de baja)", "rej", row=1),
     Node("b1", 2, 3, "Devuelve una fila por org.\ny la huella de la clave", "base"),
     Node("k2", 1, 4, "¿Coincide la clave\ncon la huella?", "dec"),
     Node("r2", 0, 4, "Rechaza el acceso\ny anota el intento\nfallido", "rej"),
     Node("k3", 1, 5, "Emite acceso de vida\ncorta y refresh token\n(se guarda su huella)", "end")],
    [("u1", "k1", "", {}), ("k1", "d1", "correo", {}), ("d1", "b1", "sí", {}), ("d1", "r1", "no", {}),
     ("b1", "k2", "fila(s)", {}), ("k2", "r2", "no", {}), ("k2", "k3", "sí", {})], 6)

# ── 2 · Renovar sesión ────────────────────────────────────────────────
fig(2, "2", "Renovar la sesión con refresh token rotativo",
    "Cada renovación entrega un refresh nuevo y deja el anterior usado; presentar uno ya usado se toma como robo y revoca toda la familia.",
    "El refresh token es de un solo uso: al renovar, CENTRAL entrega uno nuevo de la misma familia y el anterior queda usado. Si alguien presenta uno que ya se usó, se asume que fue robado y se revoca la familia entera: el usuario legítimo debe iniciar sesión otra vez. La base nunca guarda el valor del token, solo su huella, y el nuevo acceso dura entre 5 y 15 minutos y lleva solo los permisos de esa aplicación.",
    [("Aplicación cliente", 1), ("API de CENTRAL", 1), ("Base central", 2)],
    [Node("c1", 0, 0, "Pide un nuevo acceso\ncon client_id y\nrefresh token"),
     Node("k1", 1, 1, "Verifica la aplicación\n(cliente_oauth_buscar)"),
     Node("d1", 2, 2, "¿Aplicación\nactiva?", "dec"),
     Node("r1", 2, 2, "Rechaza: aplicación\nrevocada o inexistente", "rej", row=1),
     Node("k2", 1, 3, "Pide rotar el refresh\ncon la huella del nuevo:\nrotar_refresh()"),
     Node("d2", 2, 4, "¿Vigente y sin\nusar antes?", "dec"),
     Node("r2", 2, 4, "Rechaza; si ya se usó,\nse revoca la familia", "rej", row=1),
     Node("k3", 1, 5, "Emite acceso corto y el\nnuevo refresh; el viejo\nqueda usado", "end")],
    [("c1", "k1", "", {}), ("k1", "d1", "client_id", {}), ("d1", "k2", "sí", {}), ("d1", "r1", "no", {}),
     ("k2", "d2", "huella", {}), ("d2", "k3", "sí", {}), ("d2", "r2", "no", {})], 6)

# ── 3 · Cierre de sesión y revocación ─────────────────────────────────
fig(3, "3", "Cierre de sesión y revocación de accesos",
    "Dar de baja a un usuario cierra sus sesiones en la misma operación: se revocan sus refresh tokens y tokens_validos_desde avanza, y cada app descarta lo emitido antes.",
    "Revocar no borra nada: marca. Los usuarios tampoco se borran (baja lógica): si el usuario deja de estar activo (baja de un empleado), un trigger revoca sus refresh tokens, desactiva sus dispositivos y avanza tokens_validos_desde en la misma operación. Los tokens de acceso ya emitidos dejan de valer en cuanto la app consulta a CENTRAL (su caché es corta). Para un caso urgente puntual también se anota el jti en token_revocado. Hoy no hay limpieza automática de los vencidos.",
    [("Usuario o\nadministrador", 1), ("CENTRAL y la\naplicación", 1), ("Base central", 2)],
    [Node("u1", 0, 0, "Cierra sesión, o se da\nde baja a un empleado"),
     Node("k1", 1, 1, "Pide revocar sus\naccesos vigentes"),
     Node("b1", 2, 2, "Revoca refresh tokens,\nanota el jti y avanza\ntokens_validos_desde", "base"),
     Node("n1", 2, 2, "Pendiente: los vencidos\nse pueden borrar; no hay\nlimpieza automática", "base", row=1),
     Node("k2", 1, 3, "La app consulta a\nCENTRAL (caché corta)"),
     Node("d1", 2, 4, "¿Revocado o emitido\nantes de la baja?", "dec"),
     Node("r1", 2, 4, "Rechaza la petición", "rej", row=1),
     Node("g1", 1, 5, "Atiende la petición", "end")],
    [("u1", "k1", "", {}), ("k1", "b1", "revocar", {}), ("b1", "n1", "vencidos", {"style": "dash"}),
     ("b1", "k2", "", {}), ("k2", "d1", "consulta", {}), ("d1", "r1", "sí", {}), ("d1", "g1", "no", {})], 6)

# ── 4 · Alta de organización o usuario con réplica ────────────────────
fig(4, "4", "Alta de organización o usuario y réplica al ERP",
    "Solo la plataforma crea organizaciones y cada organización sus usuarios; la base audita y CENTRAL avisa a la aplicación por su API para que actualice su réplica con los mismos ids.",
    "Solo la plataforma crea organizaciones; cada organización crea las cuentas de sus propios usuarios: CENTRAL busca a la persona por documento (persona_asegurar) y le abre una cuenta en la organización; una organización no puede enlazar a una persona registrada con otro correo. CENTRAL no escribe en la base de la aplicación ni la aplicación lee la de CENTRAL: CENTRAL avisa por una API versionada (/v1) y la aplicación actualiza su propia réplica, con los mismos ids. Entre las dos bases no hay clave foránea, así que la coherencia depende de ese aviso.",
    [("Administrador", 1), ("API de CENTRAL", 1), ("Base central", 2), ("Aplicación\n(el ERP)", 1)],
    [Node("a1", 0, 0, "Crea una organización\no un usuario"),
     Node("k1", 1, 1, "Abre la transacción\ncon su contexto"),
     Node("d1", 2, 2, "¿RLS lo permite y\nlos datos son únicos?", "dec"),
     Node("r1", 2, 2, "Rechaza: organización\najena o dato repetido", "rej", row=1),
     Node("b1", 2, 3, "Guarda y audita\n(sin hash ni secretos)", "base"),
     Node("k2", 1, 4, "Arma el aviso con\nreplica_organizacion o\nreplica_usuario"),
     Node("e1", 3, 5, "Recibe el aviso en su\nAPI y actualiza registry\n(mismos ids)", "end")],
    [("a1", "k1", "", {}), ("k1", "d1", "", {}), ("d1", "b1", "sí", {}), ("d1", "r1", "no", {}),
     ("b1", "k2", "", {}), ("k2", "e1", "aviso por API /v1", {})], 6)

# ── 5 · Roles y permisos ──────────────────────────────────────────────
fig(5, "5", "Roles y permisos",
    "Cada aplicación tiene su catálogo de permisos con nombres estables (recurso:acción); cada organización arma roles y los asigna, y solo cuentan los permisos de la app que pide el token.",
    "CENTRAL dice quién tiene qué; cada aplicación decide qué hace con el permiso y lo hace cumplir. El nombre de un permiso (compras:leer) es un contrato: no cambia aunque cambie la base, y la base impide renombrarlo. Cada app solo recibe los permisos de su propio catálogo. Cada organización arma sus roles y los asigna: la base solo deja usar roles globales o propios, y nadie cambia sus propios roles ni los permisos de un rol que tiene (separación de funciones). Cada permiso lleva su descripción. Un detalle: la plataforma ve todas las organizaciones, así que ninguna restricción le impide asignar el rol de una organización a un usuario de otra.",
    [("Plataforma", 1), ("Administrador de\nla organización", 1), ("Base central", 2)],
    [Node("p1", 0, 0, "Registra la app y su\ncatálogo de permisos\n(ej. compras:leer)"),
     Node("b0", 2, 0, "Catálogo por app; el\ncódigo del permiso es\nun contrato fijo", "base"),
     Node("a1", 1, 1, "Crea un rol propio\n(o usa un rol global)"),
     Node("a2", 1, 2, "Asigna permisos\nal rol"),
     Node("d1", 2, 2, "¿El rol es suyo y\nno lo tiene él?", "dec"),
     Node("g1", 2, 3, "Permisos del\nrol guardados", "end"),
     Node("rj1", 2, 2, "Rechaza: rol ajeno,\nglobal o el propio", "rej", row=1),
     Node("a3", 1, 4, "Asigna el rol\na un usuario"),
     Node("d2", 2, 4, "¿Los ve y no es\nautoasignación?", "dec"),
     Node("g2", 2, 5, "Rol asignado: sus\npermisos son los de\nsus roles", "end"),
     Node("rj2", 2, 4, "Rechaza: de otra org.\no autoasignación", "rej", row=1)],
    [("p1", "b0", "publica", {}), ("a1", "a2", "", {}), ("a2", "d1", "", {}), ("d1", "g1", "sí", {}),
     ("d1", "rj1", "no", {}), ("a2", "a3", "después", {}), ("a3", "d2", "", {}),
     ("d2", "g2", "sí", {}), ("d2", "rj2", "no", {})], 6)

# ── 6 · Auditoría ─────────────────────────────────────────────────────
fig(6, "6", "Auditoría automática",
    "Un trigger registra toda asignación y revocación sin guardar secretos, y nadie con el rol de la API puede editar ni borrar el registro.",
    "La auditoría la hace un trigger, no la aplicación: no se puede olvidar ni saltar. Cubre organizaciones, usuarios, credenciales, roles, permisos de roles, roles de usuarios, parámetros, el catálogo de permisos, dispositivos, aplicaciones registradas, tokens revocados y la revocación de refresh tokens. Del refresh token solo se anota cuándo se revoca, no cada inicio de sesión.",
    [("Aplicación", 1), ("Base central", 2)],
    [Node("a1", 0, 0, "Asigna, revoca o cambia\nalgo sensible (roles,\npermisos, tokens, apps)"),
     Node("b1", 1, 1, "¿Es un UPDATE sin\ncambios reales?", "dec"),
     Node("x1", 1, 1, "No registra nada", "base", row=1),
     Node("b2", 1, 2, "Guarda antes y después,\nsin hash ni secretos,\ncon org. y usuario", "base"),
     Node("b3", 1, 3, "Fila en audit_log", "end"),
     Node("a2", 0, 4, "Intenta editar o\nborrar audit_log"),
     Node("r1", 1, 4, "Permiso denegado", "rej")],
    [("a1", "b1", "trigger", {}), ("b1", "b2", "no", {}), ("b1", "x1", "sí", {}),
     ("b2", "b3", "", {}), ("a2", "r1", "", {})], 5)

# ── 7 · Autorización OAuth ────────────────────────────────────────────
fig(7, "7", "Autorización OAuth: del redirect al código",
    "CENTRAL solo devuelve al usuario a una redirect_uri HTTPS registrada y exacta, y la aplicación debe comprobar que el state que vuelve es el suyo.",
    "Todo viaja por HTTPS. La redirect_uri se compara exacta con las que la aplicación registró: si no coincide, CENTRAL no redirige a ningún sitio. El state lo inventa la aplicación y CENTRAL lo devuelve sin tocarlo; la aplicación debe comprobar que es el suyo antes de seguir, para evitar ataques CSRF. El código dura 10 minutos como máximo.",
    [("Aplicación cliente", 1), ("API de CENTRAL", 1), ("Base central", 2)],
    [Node("a1", 0, 0, "Envía al usuario a\n/v1/authorize (client_id,\nredirect_uri, state)"),
     Node("k1", 1, 1, "Consulta la aplicación:\ncliente_oauth_buscar()"),
     Node("d1", 2, 2, "¿redirect_uri exacta\nde las registradas?", "dec"),
     Node("r1", 2, 2, "Rechaza sin redirigir:\nredirect_uri no válida", "rej", row=1),
     Node("k2", 1, 3, "Tras el login crea un\ncódigo de ≤ 10 minutos\nligado a la redirect_uri"),
     Node("a2", 0, 3, "¿El state que vuelve\nes el que envió?", "dec"),
     Node("r2", 0, 2, "Rechaza: posible\nataque CSRF", "rej"),
     Node("g1", 0, 4, "Sigue: canjear el\ncódigo (diagrama 8)", "end")],
    [("a1", "k1", "", {}), ("k1", "d1", "client_id", {}), ("d1", "k2", "sí", {}), ("d1", "r1", "no", {}),
     ("k2", "a2", "code + state", {}), ("a2", "g1", "sí", {}), ("a2", "r2", "no", {})], 5)

# ── 8 · Canje del código ──────────────────────────────────────────────
fig(8, "8", "Canje del código por tokens",
    "El código se canjea una sola vez, solo antes de vencer y con la redirect_uri idéntica a la del pedido; entonces CENTRAL emite el acceso corto y el refresh rotativo.",
    "La base valida todo en una sola consulta y responde con un resultado (ok, usado, vencido, redirect distinta, redirect no registrada...). El código se gasta solo si todo está bien. La redirect_uri se compara exacta, sin normalizar: una barra de más ya es otra dirección.",
    [("Aplicación cliente", 1), ("API de CENTRAL", 1), ("Base central", 2)],
    [Node("a1", 0, 0, "Canjea el código en\n/v1/token con la misma\nredirect_uri"),
     Node("k1", 1, 1, "Pide canjear con la\nhuella del código:\ncodigo_canjear()"),
     Node("d1", 2, 2, "¿Sin usar, vigente\ny redirect_uri igual?", "dec"),
     Node("r1", 2, 2, "Rechaza: usado, vencido\no redirect_uri distinta", "rej", row=1),
     Node("b1", 2, 3, "Gasta el código: queda\nusado una sola vez", "base"),
     Node("k2", 1, 4, "Emite acceso de 5 a 15\nmin y refresh rotativo", "end")],
    [("a1", "k1", "", {}), ("k1", "d1", "huella", {}), ("d1", "b1", "sí", {}), ("d1", "r1", "no", {}),
     ("b1", "k2", "ok", {})], 5)

PAGE = """<!doctype html>
<html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Flujos de la base central</title>
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Bricolage+Grotesque:opsz,wght@12..96,500;12..96,700&family=IBM+Plex+Sans:wght@400;500;600&family=IBM+Plex+Mono:wght@400;500&display=swap">
<style>
:root{--bg:#f2f4f6;--panel:#fff;--panel2:#eaeef2;--line:#d3dae1;--text:#1b2530;--muted:#5a6776;--gold:#946a0f;--gold-soft:#f4ead0;--teal:#17607b;--ok:#1c744a;--ok-soft:#dcf0e5;--bad:#a8322b;--bad-soft:#f8e1de;
--f-display:"Bricolage Grotesque","Segoe UI",system-ui,sans-serif;--f-body:"IBM Plex Sans","Segoe UI",system-ui,sans-serif;--f-mono:"IBM Plex Mono",ui-monospace,Consolas,monospace}
@media (prefers-color-scheme: dark){:root:not([data-theme="light"]){--bg:#11161c;--panel:#192029;--panel2:#212a35;--line:#2d3743;--text:#e5eaf0;--muted:#9aa7b5;--gold:#e2b552;--gold-soft:#3a3120;--teal:#74c4e0;--ok:#6bd69f;--ok-soft:#1b3328;--bad:#ff8f84;--bad-soft:#3d2321}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:16px/1.6 var(--f-body)}
main{max-width:1340px;margin:0 auto;padding:34px clamp(14px,3vw,40px) 70px}
header{border-bottom:3px solid var(--gold);padding-bottom:20px}
h1{font:700 clamp(28px,4.2vw,42px)/1.1 var(--f-display);margin:0 0 10px}
header p{margin:0;max-width:70ch;color:var(--muted)}
.legend{display:flex;flex-wrap:wrap;gap:10px 22px;margin:18px 0 6px;font-size:14px;color:var(--muted)}
.legend span{display:inline-flex;align-items:center;gap:8px}.legend svg{width:34px;height:22px}
.toc{display:flex;flex-wrap:wrap;gap:8px;margin:14px 0 0;padding:0;list-style:none}
.toc a{display:block;padding:5px 11px;border:1px solid var(--line);border-radius:999px;background:var(--panel);color:var(--text);text-decoration:none;font-size:13.5px}
.fig{margin-top:38px;background:var(--panel);border:1px solid var(--line);border-radius:12px;padding:20px clamp(14px,2vw,24px) 6px}
.fig h2{font:700 clamp(19px,2.4vw,25px)/1.2 var(--f-display);margin:0 0 14px}
.num{display:inline-block;min-width:1.7em;text-align:center;background:var(--gold-soft);color:var(--gold);border-radius:6px;padding:0 .3em;margin-right:6px;font-family:var(--f-mono);font-size:.8em}
figure{margin:0}.scroll{overflow-x:auto;border:1px solid var(--line);border-radius:8px;background:var(--bg)}
.scroll svg{display:block;width:100%;min-width:1000px;height:auto;color:var(--text)}
figcaption{margin:10px 2px 0;color:var(--muted);font-size:14.5px;max-width:95ch}
.como{margin:12px 2px 14px;font-size:15.5px;max-width:95ch}.como b{font-family:var(--f-display)}
.lane-lbl{fill:var(--panel2)}.lane-txt{fill:var(--text);font:600 12px var(--f-body)}.lane-sep{stroke:var(--line);stroke-width:1;stroke-dasharray:5 5}
.e{fill:none;stroke:currentColor;stroke-width:1.6;stroke-linejoin:round}.ebad{stroke:var(--bad)}.edash{stroke:var(--muted);stroke-dasharray:6 5}
.mk{fill:currentColor}.mkbad{fill:var(--bad)}.mkdash{fill:var(--muted)}
.n{stroke-width:1.7}.n-act{fill:var(--panel);stroke:var(--teal)}.n-base{fill:var(--gold-soft);stroke:var(--gold)}.n-dec{fill:var(--panel);stroke:var(--text)}.n-rej{fill:var(--bad-soft);stroke:var(--bad)}.n-end{fill:var(--ok-soft);stroke:var(--ok)}
.t{fill:var(--text);font:400 12px var(--f-body)}.t.b{font-weight:600}.t-rej{fill:var(--bad)}
.lbl{fill:var(--text);font:500 11.5px var(--f-mono);paint-order:stroke;stroke:var(--bg);stroke-width:4px;stroke-linejoin:round}.lbad{fill:var(--bad)}
@page{size:A4 landscape;margin:12mm}
@media print{body{background:#fff}main{padding:0}.toc{display:none}.fig{break-inside:avoid;page-break-inside:avoid;border:0;margin-top:0;padding:0 0 6mm}
.fig+.fig{break-before:page;page-break-before:always}.scroll{overflow:visible}.scroll svg{min-width:0;max-height:112mm}
.como{font-size:13.5px;margin:8px 2px 4px}figcaption{font-size:12.5px}header{break-after:page;page-break-after:always}}
</style></head><body><main>
<header><h1>Flujos de la base central</h1>
<p>Nueve procesos de serlogin_central dibujados por carriles: inicio y renovación de sesión (refresh rotativo), revocación y baja de usuarios, altas con aviso a la aplicación, roles y permisos por aplicación, auditoría y el flujo OAuth con código de autorización. Sirven para explicar al equipo qué hace la base, qué hace la API de CENTRAL y qué le toca a cada aplicación.</p>
<div class="legend">
<span><svg viewBox="0 0 34 22"><rect x="2" y="3" width="30" height="16" rx="4" class="n n-act"/></svg>Persona, aplicación o backend</span>
<span><svg viewBox="0 0 34 22"><rect x="2" y="3" width="30" height="16" rx="4" class="n n-base"/></svg>La base lo hace sola</span>
<span><svg viewBox="0 0 34 22"><polygon points="17,2 32,11 17,20 2,11" class="n n-dec"/></svg>Pregunta o decisión</span>
<span><svg viewBox="0 0 34 22"><rect x="2" y="3" width="30" height="16" rx="4" class="n n-rej"/></svg>Rechazo</span>
<span><svg viewBox="0 0 34 22"><rect x="2" y="3" width="30" height="16" rx="4" class="n n-end"/></svg>Resultado final</span>
<span><svg viewBox="0 0 34 22"><line x1="2" y1="11" x2="32" y2="11" class="e edash"/></svg>Relación secundaria</span></div>
<ul class="toc"><li><a href="#d0">0 · Contexto y RLS</a></li><li><a href="#d1">1 · Inicio de sesión</a></li><li><a href="#d2">2 · Renovar sesión</a></li><li><a href="#d3">3 · Revocación</a></li><li><a href="#d4">4 · Altas y réplica</a></li><li><a href="#d5">5 · Roles y permisos</a></li><li><a href="#d6">6 · Auditoría</a></li><li><a href="#d7">7 · Código OAuth</a></li><li><a href="#d8">8 · Canje del código</a></li></ul></header>
@@FIGS@@
</main></body></html>
"""

os.makedirs(SALIDA, exist_ok=True)
ruta_html = os.path.join(SALIDA, "FLUJOS_CENTRAL.html")
io.open(ruta_html, "w", encoding="utf-8").write(PAGE.replace("@@FIGS@@", "\n".join(FIGS)))
print("docs/central/FLUJOS_CENTRAL.html - %d diagramas" % len(FIGS))

if "--sin-pdf" not in sys.argv:
    nav = next((p for p in (r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe", r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
                            r"C:\Program Files\Google\Chrome\Application\chrome.exe", "/usr/bin/microsoft-edge", "/usr/bin/google-chrome", "/usr/bin/chromium")
                if os.path.exists(p)), None)
    if not nav:
        print("No encontré Edge ni Chrome: abre el HTML y usa Imprimir.")
        sys.exit(0)
    pdf = os.path.join(SALIDA, "FLUJOS_CENTRAL.pdf")
    if os.path.exists(pdf):
        try:
            os.remove(pdf)
        except OSError:
            pdf = pdf.replace(".pdf", "_%s.pdf" % time.strftime("%H%M"))   # abierto en un visor: Windows no deja sobrescribir
    perfil = tempfile.mkdtemp(prefix="flujos-")
    url = "file:///" + ruta_html.replace("\\", "/").replace(" ", "%20")
    subprocess.run([nav, "--headless=new", "--disable-gpu", "--no-first-run", "--user-data-dir=" + perfil, "--virtual-time-budget=8000",
                    "--no-pdf-header-footer", "--print-to-pdf=" + pdf, url], timeout=180)
    shutil.rmtree(perfil, ignore_errors=True)
    if not os.path.exists(pdf):
        print("El navegador no escribió el PDF.")
        sys.exit(1)
    datos = io.open(pdf, "rb").read().decode("latin1")
    import re
    print("%s - %d páginas" % (os.path.relpath(pdf, os.path.join(SALIDA, "..", "..")).replace("\\", "/"), len(re.findall(r"/Type\s*/Page[^s]", datos))))

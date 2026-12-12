#!/usr/bin/env bash
# Validación de una rama de dominio de flota-api.
#
#   ./scripts/validar.sh               compila, corre pruebas y revisa reglas
#   ./scripts/validar.sh --sin-tests   solo las revisiones estáticas (rápido)
#
# Sale con código 1 si algo falla. Pensado para correrlo antes de cada commit
# y antes de pedir la integración a main.

set -u
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
cd "$RAIZ" || exit 1

BASE_PKG="src/main/java/com/serlogin/api/flota"
FALLAS=0
AVISOS=0

ok()    { printf '  \033[32mOK\033[0m      %s\n' "$1"; }
falla() { printf '  \033[31mFALLA\033[0m   %s\n' "$1"; FALLAS=$((FALLAS + 1)); }
aviso() { printf '  \033[33mPENDIENTE\033[0m %s\n' "$1"; AVISOS=$((AVISOS + 1)); }
titulo(){ printf '\n== %s\n' "$1"; }

# ── 1. compila y pruebas ─────────────────────────────────────────────
titulo "1. Compilación y pruebas"
if [ "${1:-}" = "--sin-tests" ]; then
  aviso "omitido (--sin-tests)"
else
  if salida="$(./mvnw -B -q test 2>&1)"; then
    resumen="$(grep -h 'Tests run' target/surefire-reports/*.txt 2>/dev/null | sed 's/Time elapsed.*//' | tr '\n' ' ')"
    ok "compila y las pruebas pasan  ${resumen}"
  else
    falla "mvnw test falló (últimas líneas abajo)"
    printf '%s\n' "$salida" | grep -vE 'Download' | tail -15 | sed 's/^/           /'
  fi
fi

# ── 2. arquitectura hexagonal ────────────────────────────────────────
titulo "2. Arquitectura: domain y application sin dependencias de infraestructura"
mapfile -t CAPAS < <(find "$BASE_PKG" -type d \( -name domain -o -name application \) 2>/dev/null)
malos=0
for capa in "${CAPAS[@]}"; do
  if hits="$(grep -rnE '^import (org\.springframework|java\.sql|javax\.sql|jakarta\.|org\.postgresql)' "$capa" 2>/dev/null)" && [ -n "$hits" ]; then
    falla "$capa importa Spring/JDBC/Jakarta"; printf '%s\n' "$hits" | sed 's/^/           /'; malos=1
  fi
  if hits="$(grep -rnE '^import com\.serlogin\.api\.flota\..*\.infrastructure' "$capa" 2>/dev/null)" && [ -n "$hits" ]; then
    falla "$capa importa de infrastructure"; printf '%s\n' "$hits" | sed 's/^/           /'; malos=1
  fi
done
for d in $(find "$BASE_PKG" -type d -name domain 2>/dev/null); do
  if hits="$(grep -rnE '^import com\.serlogin\.api\.flota\..*\.application' "$d" 2>/dev/null)" && [ -n "$hits" ]; then
    falla "$d importa de application (domain no depende de nada)"; printf '%s\n' "$hits" | sed 's/^/           /'; malos=1
  fi
done
[ "$malos" -eq 0 ] && ok "las ${#CAPAS[@]} capas domain/application respetan la regla de dependencias"

# ── 3. contrato con el DDL: cada enum de Java contra su CHECK ─────────
titulo "3. Contrato con el DDL (los enums de Java deben tener los mismos valores que la base)"
DDL="../../database/erp/ddl_completo.sql"

# Valores permitidos por un CHECK del DDL: ddl_valores <tabla> <nombre_del_constraint>
# Se toma la tabla completa en una línea y se lee el CHECK hasta que cierra su paréntesis,
# así sirve igual si el CHECK ocupa una línea o varias.
ddl_valores() {
  sed -n "/CREATE TABLE flota\.$1 /,/^);/p" "$DDL" | tr '\n\r' '  ' | awk -v c="$2" '{
    i = index($0, "CONSTRAINT " c " CHECK"); if (!i) exit
    s = substr($0, i); p = index(s, "("); d = 0; out = ""
    for (k = p; k <= length(s); k++) { ch = substr(s, k, 1)
      if (ch == "(") d++
      if (ch == ")") { d--; if (d == 0) break }
      out = out ch }
    print out }' | grep -oE "'[a-z_]+'" | tr -d "'" | sort -u
}

# Constantes de un enum de Java, en minúscula: java_valores <archivo> <NombreEnum>
# Sin comentarios y en una sola línea; se toma lo que hay entre "{" y el primer ";" o "}".
# Las constantes deben llamarse como el valor del DDL en mayúsculas (MOTO <-> 'moto').
java_valores() {
  sed 's#//.*##' "$1" | tr '\n\r' '  ' | sed -E 's#/\*[^*]*\*+([^/*][^*]*\*+)*/##g' \
    | sed -E "s/.*enum[[:space:]]+$2[^{]*\{([^;}]*).*/\1/" \
    | tr ',' '\n' | sed -E 's/\(.*\)//' | tr -d ' \t' | grep -E '^[A-Z_]+$' | tr 'A-Z' 'a-z' | sort -u
}

# contrato <NombreEnum> <tabla> <constraint> <si falta el archivo: "aviso" o "falla">
contrato() {
  local nombre="$1" tabla="$2" cons="$3" faltante="${4:-aviso}" vals_ddl vals_java archivo
  vals_ddl="$(ddl_valores "$tabla" "$cons")"
  archivo="$(find "$BASE_PKG" -name "$nombre.java" 2>/dev/null | head -1)"
  if [ -z "$vals_ddl" ]; then
    falla "no pude leer $cons de flota.$tabla en $DDL (¿cambió el DDL?)"
  elif [ -z "$archivo" ]; then
    if [ "$faltante" = "falla" ]; then falla "falta $nombre.java"; else
      aviso "no existe $nombre.java todavía. El DDL (flota.$tabla) exige: $(echo $vals_ddl | tr ' ' ',')"; fi
  else
    vals_java="$(java_valores "$archivo" "$nombre")"
    if [ "$vals_java" = "$vals_ddl" ]; then
      ok "$nombre coincide con flota.$tabla: $(echo $vals_ddl | tr ' ' ',')"
    else
      falla "$nombre no coincide con flota.$tabla"
      printf '           DDL : %s\n           Java: %s\n' "$(echo $vals_ddl | tr ' ' ',')" "$(echo $vals_java | tr ' ' ',')"
    fi
  fi
}

contrato CategoriaVehiculo tipo_vehiculo ck_tipo_vehiculo_categoria aviso   # lo estás construyendo
contrato EstadoVehiculo    vehiculo      ck_vehiculo_estado         falla   # ya existe: debe coincidir
contrato EstadoTraslado    traslado_vehiculo ck_traslado_estado     falla   # ya existe: debe coincidir

# ── 4. pruebas del dominio tipo de vehículo ──────────────────────────
titulo "4. Pruebas del dominio tipo de vehículo"
TEST="$(find src/test -name 'TipoVehiculoTest.java' 2>/dev/null | head -1)"
if [ -z "$TEST" ]; then
  aviso "no existe TipoVehiculoTest.java todavía (se esperan >= 8 pruebas, ver guía §4)"
else
  n="$(grep -c '@Test' "$TEST")"
  if [ "$n" -ge 8 ]; then ok "TipoVehiculoTest tiene $n pruebas"; else falla "TipoVehiculoTest tiene $n pruebas; se esperan >= 8 (una por regla, ver guía §4)"; fi
fi

# ── 5. higiene del repositorio ───────────────────────────────────────
titulo "5. Higiene del repositorio"
if git rev-parse --git-dir >/dev/null 2>&1; then
  base="$(git merge-base HEAD origin/dominio/vehiculo 2>/dev/null || git merge-base HEAD origin/main 2>/dev/null || true)"
  if [ -n "$base" ]; then
    n="$(git log "$base"..HEAD --format=%B | grep -ci 'co-authored-by')"
    [ "$n" -eq 0 ] && ok "ningún commit de la rama lleva línea de coautor" || falla "$n commit(s) con línea Co-Authored-By"
  else
    aviso "no encontré commit base para revisar coautores"
  fi
  sens="$(git ls-files | grep -iE '(^|/)\.env($|\.)|\.csv$|\.xlsx$|\.dump$|credencial|secret' | grep -v '\.env\.example' || true)"
  [ -z "$sens" ] && ok "no hay .env, CSV, Excel ni credenciales versionados" || { falla "archivos sensibles versionados:"; printf '%s\n' "$sens" | sed 's/^/           /'; }
  # El DDL oficial solo lo cambia el responsable, en una rama chore/esquema-*. Falla si hay cambios sin
  # commitear, o commits de esta rama sobre el DDL que no vengan de una rama chore/esquema-*.
  DDLS="../../database/erp/ddl_completo.sql ../../database/erp/rls.sql"
  ddl_tocado=0
  git diff --quiet HEAD -- $DDLS 2>/dev/null || ddl_tocado=1
  if [ -n "$base" ]; then
    for c in $(git log "$base"..HEAD --format=%H -- $DDLS); do
      git branch -a --contains "$c" 2>/dev/null | grep -q 'chore/esquema-' || ddl_tocado=1
    done
  fi
  if [ "$ddl_tocado" -eq 1 ]; then
    falla "el DDL oficial (../../database/erp/ddl_completo.sql, ../../database/erp/rls.sql) fue modificado fuera de una rama chore/esquema-*"
  else
    ok "el DDL oficial es el de una rama chore/esquema-* (no lo tocó esta rama)"
  fi
fi

# ── resumen ──────────────────────────────────────────────────────────
printf '\n'
if [ "$FALLAS" -gt 0 ]; then
  printf '\033[31mRESULTADO: %d falla(s), %d pendiente(s). No integrar.\033[0m\n' "$FALLAS" "$AVISOS"; exit 1
elif [ "$AVISOS" -gt 0 ]; then
  printf '\033[33mRESULTADO: sin fallas, %d pendiente(s). Aún no está listo.\033[0m\n' "$AVISOS"; exit 0
else
  printf '\033[32mRESULTADO: todo en orden. Listo para pedir la integración a main.\033[0m\n'; exit 0
fi

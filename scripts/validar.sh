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

# ── 3. contrato con el DDL: categorías de tipo_vehiculo ──────────────
titulo "3. Contrato con el DDL (categorías de tipo_vehiculo)"
DDL="db/02_flota.sql"
# Valores del CHECK, p. ej. 'moto','auto',... (las líneas del CHECK de la tabla tipo_vehiculo)
ddl_vals="$(sed -n '/CREATE TABLE flota.tipo_vehiculo/,/^);/p' "$DDL" \
  | sed -n "/ck_tipo_vehiculo_categoria/,/))/p" | grep -oE "'[a-z_]+'" | tr -d "'" | sort -u)"
ENUM="$(find "$BASE_PKG" -name 'CategoriaVehiculo.java' 2>/dev/null | head -1)"
if [ -z "$ddl_vals" ]; then
  falla "no pude leer las categorías de $DDL (¿cambió el DDL?)"
elif [ -z "$ENUM" ]; then
  aviso "no existe CategoriaVehiculo.java todavía. El DDL exige: $(echo $ddl_vals | tr ' ' ',')"
else
  # Sin comentarios, en una sola línea; se toma lo que hay entre "{" y el primer ";" o "}".
  # Sirve igual si el enum está en una línea o en varias. Las constantes deben llamarse como
  # el valor del DDL en mayúsculas (MOTO <-> 'moto').
  cuerpo="$(sed 's#//.*##' "$ENUM" | tr '\n\r' '  ' | sed -E 's#/\*[^*]*\*+([^/*][^*]*\*+)*/##g' \
            | sed -E 's/.*enum[[:space:]]+CategoriaVehiculo[^{]*\{([^;}]*).*/\1/')"
  java_vals="$(printf '%s' "$cuerpo" | tr ',' '\n' | sed -E 's/\(.*\)//' | tr -d ' \t' | grep -E '^[A-Z_]+$' | tr 'A-Z' 'a-z' | sort -u)"
  if [ "$java_vals" = "$ddl_vals" ]; then
    ok "CategoriaVehiculo coincide con el DDL: $(echo $ddl_vals | tr ' ' ',')"
  else
    falla "CategoriaVehiculo no coincide con el DDL"
    printf '           DDL : %s\n           Java: %s\n' "$(echo $ddl_vals | tr ' ' ',')" "$(echo $java_vals | tr ' ' ',')"
  fi
fi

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
  # modificado = cambios sin commitear, o cambios ya commiteados en esta rama respecto a su base
  ddl_tocado=0
  git diff --quiet HEAD -- db/02_flota.sql 2>/dev/null || ddl_tocado=1
  if [ -n "$base" ]; then
    git diff --quiet "$base" HEAD -- db/02_flota.sql 2>/dev/null || ddl_tocado=1
  fi
  if [ "$ddl_tocado" -eq 1 ]; then
    falla "db/02_flota.sql fue modificado (es copia del DDL oficial; no se toca)"
  else
    ok "db/02_flota.sql intacto"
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

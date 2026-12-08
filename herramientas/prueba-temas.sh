#!/bin/bash
# Prueba de arranque de Andromeda Capsule.
#
# Abre la app recién compilada en modo de prueba: la app recorre sola todos los temas (con la lista vacía,
# con cambios rápidos y con una cápsula de prueba) y este guion le toma una captura a cada pantalla.
# Falla si la app se cierra sola, y entonces resume el informe de fallos de macOS.
#
#   herramientas/prueba-temas.sh [carpeta de salida]
set -u
cd "$(dirname "$0")/.."

EJECUTABLE="build/Andromeda Capsule.app/Contents/MacOS/AndromedaCapsule"
DOMINIO="com.andromedaphantom.capsule"
SALIDA="${1:-/tmp/prueba-capsule}"
TODOS="sala,nebulosa,codigo,steampunk,sakura,kintsugi,vaporwave"
SIN_LLUVIA="sala,nebulosa,steampunk,sakura,kintsugi,vaporwave"
mkdir -p "$SALIDA/capturas"

if [ ! -x "$EJECUTABLE" ]; then
  echo "No encuentro la app compilada. Corre primero ./construir.sh"
  exit 1
fi

echo "Pantalla: $(system_profiler SPDisplaysDataType 2>/dev/null | grep -i resolution | head -1 | xargs)"

# Sin avisos de macOS que tapen la pantalla ni ventanas restauradas de una vez anterior.
defaults write com.apple.CrashReporter DialogType none
defaults write "$DOMINIO" ApplePersistenceIgnoreState -bool YES
defaults write "$DOMINIO" actualizarSola -bool false

# Toma la captura de una ventana (o de la pantalla completa si no se puede) y la deja en JPEG.
capturar() {
  local ventana="$1" destino="$2"
  if [ "$ventana" -gt 0 ] 2>/dev/null && screencapture -x -o -l"$ventana" "$destino.png" 2>>"$SALIDA/capturas.log"; then
    :
  else
    screencapture -x "$destino.png" 2>>"$SALIDA/capturas.log" || return 0
  fi
  if sips -s format jpeg -s formatOptions 82 "$destino.png" --out "$destino.jpg" >/dev/null 2>&1; then
    rm -f "$destino.png"
  fi
}

# Abre la app y la acompaña hasta que termina.
# (Las variables van con llaves: el bash de macOS toma una letra acentuada pegada al nombre como parte de él.)
#   $1: nombre de la pasada   $2: tema guardado al abrir   $3: temas que recorre
pasada() {
  local nombre="$1" tema="$2" temas="$3"
  local marcas="$SALIDA/marcas-$nombre"
  mkdir -p "$marcas"
  defaults write "$DOMINIO" tema "$tema"
  echo "Pasada ${nombre}: abre con el tema ${tema} y recorre: ${temas}"
  CAPSULE_PRUEBA="$marcas" CAPSULE_PRUEBA_TEMAS="$temas" "$EJECUTABLE" > "$SALIDA/app-$nombre.log" 2>&1 &
  local pid=$!
  # Con todas las pantallas (motor GPU, Windows, suspender…) una pasada completa ya ronda los 5 minutos.
  local limite=$((SECONDS + 480))
  local marca base
  while kill -0 "$pid" 2>/dev/null; do
    for marca in "$marcas"/*.listo; do
      [ -e "$marca" ] || continue
      base="$(basename "$marca" .listo)"
      [ -e "$marcas/$base.hecho" ] && continue
      capturar "$(cat "$marca")" "$SALIDA/capturas/$nombre-$base"
      touch "$marcas/$base.hecho"
    done
    if [ "$SECONDS" -gt "$limite" ]; then
      echo "  La app no terminó en 8 minutos; la cierro."
      kill -9 "$pid" 2>/dev/null
      wait "$pid" 2>/dev/null
      return 124
    fi
    sleep 0.15
  done
  wait "$pid"
  local codigo=$?
  local ultima
  ultima="$(ls "$marcas" | grep '\.listo$' | sort | tail -1)"
  echo "  Terminó con código $codigo. Última pantalla que alcanzó: ${ultima%.listo}"
  if [ "$codigo" -eq 0 ] && [ -e "$marcas/9-fin.listo" ]; then
    return 0
  fi
  if [ "$codigo" -eq 0 ]; then
    return 1
  fi
  return "$codigo"
}

# Muestra lo último que escribió la app y el resumen del informe de fallos de macOS.
diagnostico() {
  local nombre="$1"
  echo "  Lo último que escribió la app:"
  tail -n 30 "$SALIDA/app-$nombre.log" | sed 's/^/    /'
  local informe="" intento
  for intento in $(seq 1 40); do
    informe="$(ls -t "$HOME/Library/Logs/DiagnosticReports"/AndromedaCapsule*.ips 2>/dev/null | head -1)"
    [ -n "$informe" ] && break
    sleep 1
  done
  if [ -n "$informe" ]; then
    echo "  Informe de fallos de macOS:"
    python3 herramientas/resumir_fallo.py "$informe" | xcrun swift-demangle > "$SALIDA/fallo-$nombre.txt"
    sed 's/^/    /' "$SALIDA/fallo-$nombre.txt"
    mv "$informe" "$SALIDA/fallo-$nombre.ips"
    local motivo
    motivo="$(grep -m1 -E '^Mensaje de' "$SALIDA/fallo-$nombre.txt" || head -1 "$SALIDA/fallo-$nombre.txt")"
    echo "::error title=La app se cerró sola (pasada $nombre)::$motivo"
  else
    echo "  macOS no dejó informe de fallos."
    echo "::error title=La app se cerró sola (pasada $nombre)::Sin informe de fallos; revisa app-$nombre.log"
  fi
}

ESTADO=0
if pasada completa codigo "$TODOS"; then
  echo "La app abrió con Lluvia de código y recorrió todos los temas sin cerrarse."
else
  ESTADO=1
  diagnostico completa
  # Otra pasada sin la lluvia de código, para saber si los demás temas están bien y tener sus capturas.
  if pasada sin-lluvia sala "$SIN_LLUVIA"; then
    echo "Sin Lluvia de código, la app recorre los demás temas sin cerrarse."
  else
    diagnostico sin-lluvia
  fi
fi

echo "Capturas: $(ls "$SALIDA/capturas" | wc -l | xargs)"
exit "$ESTADO"

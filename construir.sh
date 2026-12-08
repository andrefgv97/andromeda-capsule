#!/bin/bash
# Compila Andromeda Capsule sin Xcode: solo necesita las herramientas de línea de comandos de Apple.
#
#   ./construir.sh               compila para este Mac y deja la app en build/
#   ./construir.sh --instalar    además la copia a Aplicaciones y la abre
#   ./construir.sh --universal   una sola app para Mac con Apple Silicon y con Intel
#
# Si antes se compiló el motor GPU (motor/construir-libkrun.sh y motor/construir-motor.sh, solo en Apple Silicon),
# la app lo lleva dentro, en Contents/Helpers. Sin él, la app funciona igual con el motor de Apple.
set -euo pipefail
cd "$(dirname "$0")"

NOMBRE="Andromeda Capsule"
EJECUTABLE="AndromedaCapsule"
MINIMO="14.0"
APP="build/$NOMBRE.app"
MOTOR="build-motor/Motor GPU.app"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Faltan las herramientas de línea de comandos de Apple."
  echo "Instálalas con:  xcode-select --install"
  exit 1
fi

if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = "1" ]; then
  ARQUITECTURAS=(arm64)
else
  ARQUITECTURAS=(x86_64)
fi
INSTALAR=0
for opcion in "$@"; do
  case "$opcion" in
    --universal) ARQUITECTURAS=(arm64 x86_64) ;;
    --instalar) INSTALAR=1 ;;
    *) echo "Opción desconocida: $opcion"; exit 1 ;;
  esac
done

SDK="$(xcrun --sdk macosx --show-sdk-path)"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj

BINARIOS=()
for arq in "${ARQUITECTURAS[@]}"; do
  echo "Compilando para $arq (puede tardar un par de minutos)…"
  xcrun swiftc -O -swift-version 5 -parse-as-library \
    -sdk "$SDK" -target "$arq-apple-macos$MINIMO" \
    -module-name "$EJECUTABLE" \
    Fuentes/*.swift \
    -o "build/obj/$EJECUTABLE-$arq"
  BINARIOS+=("build/obj/$EJECUTABLE-$arq")
done

if [ "${#BINARIOS[@]}" -gt 1 ]; then
  lipo -create "${BINARIOS[@]}" -output "$APP/Contents/MacOS/$EJECUTABLE"
else
  cp "${BINARIOS[0]}" "$APP/Contents/MacOS/$EJECUTABLE"
fi

cp Recursos/Info.plist "$APP/Contents/Info.plist"
cp Recursos/AppIcon.icns Recursos/*.wav "$APP/Contents/Resources/"

# El motor GPU ya viene firmado por dentro; la firma de la app lo sella tal cual (sin --deep).
if [ -d "$MOTOR" ]; then
  mkdir -p "$APP/Contents/Helpers"
  ditto "$MOTOR" "$APP/Contents/Helpers/Motor GPU.app"
  echo "Incluido el motor GPU."
fi

# El permiso de virtualización es obligatorio para usar Virtualization.framework.
# La firma local ("-") basta para usar la app en tu propio Mac.
echo "Firmando con el permiso de virtualización…"
codesign --force --sign - --entitlements Recursos/AndromedaCapsule.entitlements "$APP"
# La misma revisión que hace el actualizador antes de instalar una versión nueva.
codesign --verify --deep --strict "$APP"

if [ "$INSTALAR" -eq 1 ]; then
  DESTINO="/Applications"
  [ -w "$DESTINO" ] || DESTINO="$HOME/Applications"
  mkdir -p "$DESTINO"
  rm -rf "$DESTINO/$NOMBRE.app"
  ditto "$APP" "$DESTINO/$NOMBRE.app"
  echo "Instalada en: $DESTINO/$NOMBRE.app"
  open "$DESTINO/$NOMBRE.app"
else
  echo "Lista: $APP"
  echo "Ábrela con:  open \"$APP\""
fi

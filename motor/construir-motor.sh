#!/bin/bash
# Compila el motor GPU (la app auxiliar «Motor GPU.app») con el libkrun que dejó motor/construir-libkrun.sh y el
# gvproxy de motor/construir-gvproxy.sh (la red), la firma de adentro hacia afuera y comprueba que cargue con todas
# sus bibliotecas, que gvproxy abra la red y que libkrun acepte las carpetas compartidas.
#
#   motor/construir-motor.sh [carpeta de libkrun]      (por omisión: build-motor/libkrun)
#   GVPROXY=carpeta motor/construir-motor.sh           (por omisión: build-motor/gvproxy)
#
# Deja build-motor/Motor GPU.app. construir.sh la mete en Andromeda Capsule.app/Contents/Helpers.
set -euo pipefail
cd "$(dirname "$0")/.."

LIBKRUN="${1:-build-motor/libkrun}"
GVPROXY="${GVPROXY:-build-motor/gvproxy}"
APP="build-motor/Motor GPU.app"
EJECUTABLE="motor-gpu"
MINIMO="15.0"

if [ "$(uname -m)" != "arm64" ]; then
  echo "El motor GPU solo se compila en Mac con Apple Silicon."
  exit 1
fi
if [ ! -f "$LIBKRUN/lib/libkrun.1.dylib" ]; then
  echo "Falta libkrun en $LIBKRUN. Corre primero motor/construir-libkrun.sh"
  exit 1
fi
if [ ! -x "$GVPROXY/gvproxy" ]; then
  echo "Falta gvproxy en $GVPROXY. Corre primero motor/construir-gvproxy.sh"
  exit 1
fi

SDK="$(xcrun --sdk macosx --show-sdk-path)"
LIBKRUN_ABS="$(cd "$LIBKRUN" && pwd)"
rm -rf "$APP" build-motor/obj
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks" build-motor/obj

echo "Compilando el motor GPU…"
xcrun swiftc -O -swift-version 5 -parse-as-library \
  -sdk "$SDK" -target "arm64-apple-macos$MINIMO" \
  -module-name MotorGPU \
  -I motor/CKrun -Xcc -I"$LIBKRUN_ABS/include" \
  -L "$LIBKRUN_ABS/lib" \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  motor/Fuentes/*.swift \
  -o "build-motor/obj/$EJECUTABLE"

cp "build-motor/obj/$EJECUTABLE" "$APP/Contents/MacOS/$EJECUTABLE"
for dylib in "$LIBKRUN"/lib/*.dylib; do
  [ -L "$dylib" ] && continue
  cp "$dylib" "$APP/Contents/Frameworks/"
done
cp "$LIBKRUN/firmware/KRUN_EFI.silent.fd" "$APP/Contents/Resources/"
cp -R "$LIBKRUN/LICENCIAS" "$APP/Contents/Resources/LICENCIAS"
# La red: gvproxy va junto al motor, que lo arranca para cada cápsula; sus licencias, con las demás.
cp "$GVPROXY/gvproxy" "$APP/Contents/MacOS/gvproxy"
cp -R "$GVPROXY/LICENCIAS/." "$APP/Contents/Resources/LICENCIAS/"
cp "$GVPROXY/modulos.txt" "$APP/Contents/Resources/LICENCIAS/gvproxy-modulos.txt"
cp motor/Recursos/AVISOS.txt Recursos/AppIcon.icns "$APP/Contents/Resources/"

# Misma versión que la app principal.
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Recursos/Info.plist)
COMPILACION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Recursos/Info.plist)
cp motor/Recursos/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $COMPILACION" \
  "$APP/Contents/Info.plist"

# De adentro hacia afuera: cada biblioteca, gvproxy y después la app, con el permiso de Hypervisor.framework.
for dylib in "$APP"/Contents/Frameworks/*.dylib; do
  codesign --force --sign - "$dylib"
done
codesign --force --sign - "$APP/Contents/MacOS/gvproxy"
codesign --force --sign - --entitlements motor/Recursos/MotorGPU.entitlements "$APP"
codesign --verify --strict --verbose=1 "$APP"
echo "Permisos del motor:"
codesign -d --entitlements - "$APP" 2>/dev/null || true

# Abre el motor sin arrancar nada: falla si falta una biblioteca, una función de libkrun o el firmware, si gvproxy
# no abre su socket o si libkrun rechaza la red o las carpetas compartidas.
"$APP/Contents/MacOS/$EJECUTABLE" --comprobar
echo "Listo: $APP ($(du -sh "$APP" | cut -f1))"

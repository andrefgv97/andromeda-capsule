#!/bin/bash
# Compila el motor GPU (la app auxiliar «Motor GPU.app») con el libkrun que dejó motor/construir-libkrun.sh,
# la firma de adentro hacia afuera y comprueba que cargue con todas sus bibliotecas.
#
#   motor/construir-motor.sh [carpeta de libkrun]      (por omisión: build-motor/libkrun)
#
# Deja build-motor/Motor GPU.app. construir.sh la mete en Andromeda Capsule.app/Contents/Helpers.
set -euo pipefail
cd "$(dirname "$0")/.."

LIBKRUN="${1:-build-motor/libkrun}"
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
cp motor/Recursos/AVISOS.txt Recursos/AppIcon.icns "$APP/Contents/Resources/"

# Misma versión que la app principal.
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Recursos/Info.plist)
COMPILACION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Recursos/Info.plist)
cp motor/Recursos/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $COMPILACION" \
  "$APP/Contents/Info.plist"

# De adentro hacia afuera: cada biblioteca y después la app, con el permiso de Hypervisor.framework.
for dylib in "$APP"/Contents/Frameworks/*.dylib; do
  codesign --force --sign - "$dylib"
done
codesign --force --sign - --entitlements motor/Recursos/MotorGPU.entitlements "$APP"
codesign --verify --strict --verbose=1 "$APP"
echo "Permisos del motor:"
codesign -d --entitlements - "$APP" 2>/dev/null || true

# Abre el motor sin arrancar nada: falla si falta una biblioteca, una función de libkrun o el firmware.
"$APP/Contents/MacOS/$EJECUTABLE" --comprobar
echo "Listo: $APP ($(du -sh "$APP" | cut -f1))"

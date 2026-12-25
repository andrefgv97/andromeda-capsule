#!/bin/bash
# Cambia el firmware del paquete QEMU para Mac con Intel sin compilar lo demás otra vez: toma el paquete que ya está
# publicado en una versión anterior (hecho con qemu/construir-qemu.sh), le pone el OVMF de qemu/firmware.py y lo deja
# en <carpeta>/listo, igual que esa receta.
#
# Desde septiembre de 2026 Homebrew ya no da programas hechos para Intel: la receta completa tiene que compilar hasta
# cmake y Python, tarda horas y se detiene a medio camino.
#
#   qemu/cambiar-firmware.sh [carpeta de trabajo]      (por omisión: build-qemu)
set -euo pipefail
cd "$(dirname "$0")/.."

URL_BASE="https://github.com/andrefgv97/andromeda-capsule/releases/download/v1.14.3/Andromeda-Capsule-QEMU-x86_64.zip"
SHA_BASE="d9b61c8efd75bcdac8b9b24b0680eda2054b47d3763049bb93e662d3c0ac0b30"
VERSION_PAQUETE="10.2.1-4"
ARCHIVO="Andromeda-Capsule-QEMU-x86_64.zip"

SALIDA="${1:-build-qemu}"
mkdir -p "$SALIDA"
SALIDA="$(cd "$SALIDA" && pwd)"
PAQ="$SALIDA/QEMU"
LISTO="$SALIDA/listo"
rm -rf "$PAQ" "$LISTO"
mkdir -p "$LISTO"

curl -fsSL --retry 3 -o "$SALIDA/base.zip" "$URL_BASE"
if [ "$(shasum -a 256 "$SALIDA/base.zip" | awk '{print $1}')" != "$SHA_BASE" ]; then
  echo "El paquete publicado no coincide con su huella."
  exit 1
fi
ditto -x -k "$SALIDA/base.zip" "$SALIDA"

python3 -I qemu/firmware.py "$SALIDA/firmware" windows11
rm "$PAQ"/share/ovmf/*
cp "$SALIDA/firmware/ovmf-windows11-codigo.fd" "$PAQ/share/ovmf/OVMF_CODE_4M.fd"
cp "$SALIDA/firmware/ovmf-windows11-variables.fd" "$PAQ/share/ovmf/OVMF_VARS_4M.fd"
cp "$SALIDA/firmware/ovmf-windows11-licencia.txt" "$PAQ/LICENCIAS/ovmf-debian.txt"
python3 -I - "$PAQ" "$SALIDA/firmware/firmware.txt" "$VERSION_PAQUETE" <<'PY'
import json, re, sys
paquete, firmware, version = sys.argv[1:]
origen = open(firmware, encoding="utf-8").read()
fuentes = open(f"{paquete}/FUENTES.txt", encoding="utf-8").read()
nuevas, cambios = re.subn(r"(Firmware UEFI \([^\n]*\n).*?\n(?=\n)", lambda m: m[1] + origen, fuentes, flags=re.S)
if cambios != 1:
    sys.exit("FUENTES.txt no trae el firmware donde se esperaba.")
nuevas = nuevas.replace("se armó con qemu/construir-qemu.sh,", "se armó con qemu/construir-qemu.sh y qemu/cambiar-firmware.sh,")
open(f"{paquete}/FUENTES.txt", "w", encoding="utf-8").write(nuevas)
datos = json.load(open(f"{paquete}/paquete.json"))
datos.update(version=version, ovmf=origen.split()[0])
json.dump(datos, open(f"{paquete}/paquete.json", "w"))
print(nuevas, datos, sep="\n")
PY

# --- Pruebas: las firmas siguen intactas y el firmware admite Arranque seguro. El arranque completo, con TPM, disco y
#     red, lo prueba después qemu/probar-suspender.py.
codesign --verify --strict --deep "$PAQ/Windows.app"
for archivo in "$PAQ"/bin/* "$PAQ"/lib/*.dylib; do
  codesign --verify --strict "$archivo"
done
python3 -I qemu/probar-arranque-seguro.py "$PAQ/Windows.app/Contents/MacOS/qemu-system-x86_64" "$PAQ/share/qemu" \
  "$PAQ/share/ovmf/OVMF_CODE_4M.fd" "$PAQ/share/ovmf/OVMF_VARS_4M.fd"

(cd "$SALIDA" && ditto -c -k --keepParent QEMU "$LISTO/$ARCHIVO")
printf '{"archivo": "%s", "sha256": "%s", "tamano": %s, "version": "%s"}\n' "$ARCHIVO" \
  "$(shasum -a 256 "$LISTO/$ARCHIVO" | awk '{print $1}')" "$(stat -f %z "$LISTO/$ARCHIVO")" "$VERSION_PAQUETE" > "$LISTO/qemu.json"
cat "$LISTO/qemu.json"

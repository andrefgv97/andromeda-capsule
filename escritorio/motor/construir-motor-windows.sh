#!/usr/bin/env bash
# Arma el motor QEMU que va dentro de Andromeda Capsule para Windows (x64).
#
# Se corre en MSYS2 (entorno UCRT64), en Windows; en GitHub lo hace .github/workflows/compilar-escritorio.yml.
# Uso: motor/construir-motor-windows.sh <carpeta de trabajo>
#
# Qué deja en <carpeta de trabajo>/listo/motor:
#   qemu-system-x86_64.exe, qemu-img.exe y sus bibliotecas (.dll)
#   datos/       lo que QEMU necesita de pc-bios (ROM de video y teclado)
#   firmware/    OVMF de Debian (UEFI)
#   LICENCIAS/ y FUENTES.txt   de dónde sale el código de cada pieza (GPL)
#   motor.json   versión del paquete
#
# QEMU se compila solo para x86_64, con WHPX (la Plataforma del hipervisor de Windows), VNC, red de usuario (slirp),
# sonido DirectSound y el portapapeles (vdagent). Sin ventanas propias: la pantalla se ve dentro de la app.
set -euo pipefail

VERSION_QEMU=11.2.0
REVISION=1

AQUI="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$1"
TRABAJO="$(cd "$1" && pwd)"
PAQ="$TRABAJO/listo/motor"
rm -rf "$PAQ" "$TRABAJO/prefijo"
mkdir -p "$PAQ/datos/keymaps" "$PAQ/firmware" "$PAQ/LICENCIAS"

PAQUETES=(gcc pkgconf ninja python glib2 pixman libslirp libjpeg-turbo zlib zstd spice-protocol dtc libgcrypt)
pacman -S --needed --noconfirm "${PAQUETES[@]/#/mingw-w64-ucrt-x86_64-}" make diffutils tar xz patch bison flex
pip --version >/dev/null 2>&1 || true

echo "== Fuente de QEMU $VERSION_QEMU"
URL_QEMU="https://download.qemu.org/qemu-$VERSION_QEMU.tar.xz"
[ -f "$TRABAJO/qemu.tar.xz" ] || curl -fsSL --retry 5 -o "$TRABAJO/qemu.tar.xz" "$URL_QEMU"
SHA_REAL="$(sha256sum "$TRABAJO/qemu.tar.xz" | cut -d' ' -f1)"
echo "sha256 $SHA_REAL"
SHA_ESPERADO="$(cat "$AQUI/qemu.sha256")"
[ "$SHA_REAL" = "$SHA_ESPERADO" ] || { echo "La fuente de QEMU no coincide con motor/qemu.sha256"; exit 1; }
rm -rf "$TRABAJO/qemu"
mkdir -p "$TRABAJO/qemu"
# Los enlaces simbólicos de roms/ no hacen falta y en Windows fallan.
tar xf "$TRABAJO/qemu.tar.xz" -C "$TRABAJO/qemu" --strip-components=1 --exclude='*/roms/*' || true
for parche in "$AQUI"/parches/*.patch; do echo "Parche: $(basename "$parche")"; patch -d "$TRABAJO/qemu" -p1 < "$parche"; done

OPCIONES=(
  --target-list=x86_64-softmmu --without-default-features --enable-system --enable-tools
  --enable-whpx --enable-tcg --enable-pixman --enable-slirp --enable-vnc --enable-vnc-jpeg --enable-gcrypt --enable-zstd
  --enable-spice-protocol --enable-dsound --enable-vdi --enable-vmdk --enable-vhdx --enable-vpc
  --disable-docs --disable-werror --disable-debug-info
)
echo "== Configurar"
mkdir -p "$TRABAJO/qemu/build"
cd "$TRABAJO/qemu/build"
../configure --prefix="$TRABAJO/prefijo" "${OPCIONES[@]}" > "$TRABAJO/configurar.log" 2>&1 \
  || { tail -60 "$TRABAJO/configurar.log"; exit 1; }
grep -E "WHPX|VNC support|slirp support|DirectSound|spice protocol|VNC JPEG" "$TRABAJO/configurar.log" || true
echo "== Compilar"
ninja > "$TRABAJO/compilar.log" 2>&1 || { tail -80 "$TRABAJO/compilar.log"; exit 1; }
tail -1 "$TRABAJO/compilar.log"

echo "== Armar el paquete"
cp qemu-system-x86_64.exe qemu-img.exe "$PAQ/"
strip "$PAQ/qemu-system-x86_64.exe" "$PAQ/qemu-img.exe"
# Las bibliotecas de MSYS2 que usan los dos programas (las de Windows no se copian).
for exe in "$PAQ/qemu-system-x86_64.exe" "$PAQ/qemu-img.exe"; do
  ldd "$exe" | awk '/\/ucrt64\/bin\//{print $3}'
done | sort -u > "$TRABAJO/dlls.txt"
while read -r dll; do cp "$dll" "$PAQ/"; done < "$TRABAJO/dlls.txt"
cd "$TRABAJO/qemu/pc-bios"
cp vgabios-virtio.bin vgabios-stdvga.bin vgabios-ramfb.bin kvmvapic.bin linuxboot_dma.bin bios-256k.bin efi-virtio.rom efi-e1000e.rom \
  "$PAQ/datos/"
cp keymaps/en-us "$PAQ/datos/keymaps/" 2>/dev/null || cp "$TRABAJO/qemu/build/pc-bios/keymaps/en-us" "$PAQ/datos/keymaps/"
python3 -I "$AQUI/firmware.py" "$(cygpath -w "$PAQ/firmware")"

echo "== Licencias y fuentes"
cp "$TRABAJO/qemu/COPYING" "$PAQ/LICENCIAS/qemu-GPL-2.0.txt"
cp "$TRABAJO/qemu/COPYING.LIB" "$PAQ/LICENCIAS/qemu-LGPL-2.1.txt"
mv "$PAQ/firmware/ovmf-licencia.txt" "$PAQ/LICENCIAS/ovmf-debian.txt"
: > "$TRABAJO/duenos.txt"
while read -r dll; do pacman -Qoq "$dll"; done < "$TRABAJO/dlls.txt" | sort -u > "$TRABAJO/duenos.txt"
while read -r paquete; do
  corto="${paquete#mingw-w64-ucrt-x86_64-}"
  for carpeta in "/ucrt64/share/licenses/$corto" "/ucrt64/share/licenses/${corto%-libs}" "/ucrt64/share/licenses/gcc-libs"; do
    if [ -d "$carpeta" ]; then
      mkdir -p "$PAQ/LICENCIAS/$corto"
      cp -r "$carpeta/." "$PAQ/LICENCIAS/$corto/"
      break
    fi
  done
done < "$TRABAJO/duenos.txt"
{
  echo "Motor QEMU de Andromeda Capsule para Windows, paquete $VERSION_QEMU-$REVISION"
  echo
  echo "QEMU $VERSION_QEMU (GPL-2.0): $URL_QEMU"
  echo "  sha256 $SHA_REAL"
  echo "  opciones: ${OPCIONES[*]}"
  echo "  cambios en el código (escritorio/motor/parches): $(cd "$AQUI/parches" && ls | tr '\n' ' ')"
  echo
  echo "Firmware UEFI (paquete ovmf de Debian, EDK2, BSD-2-Clause-Patent)"
  python3 -I -c "import json,sys; d=json.load(open(sys.argv[1])); print('  %s %s\n  sha256 %s' % (d['version'], d['url'], d['sha256']))" "$(cygpath -w "$PAQ/firmware/firmware.json")"
  echo
  echo "Bibliotecas de MSYS2 (UCRT64); la fuente de cada una está en https://repo.msys2.org/mingw/sources/"
  while read -r paquete; do pacman -Q "$paquete" | sed 's/^/  /'; done < "$TRABAJO/duenos.txt"
  echo
  echo "Este paquete se armó con escritorio/motor/construir-motor-windows.sh, en la repo andrefgv97/andromeda-capsule."
} > "$PAQ/FUENTES.txt"
rm -f "$PAQ/firmware/firmware.json"
printf '{"version": "%s-%s", "qemu": "%s", "sistema": "windows"}\n' "$VERSION_QEMU" "$REVISION" "$VERSION_QEMU" > "$PAQ/motor.json"

echo "== Probar que abre sin MSYS2 en el PATH"
cd "$PAQ"
env PATH="/c/Windows/System32:/c/Windows" ./qemu-system-x86_64.exe --version
env PATH="/c/Windows/System32:/c/Windows" ./qemu-img.exe --version | head -1
./qemu-system-x86_64.exe -accel help
./qemu-system-x86_64.exe -chardev help | grep qemu-vdagent || { echo "Falta qemu-vdagent"; exit 1; }
./qemu-system-x86_64.exe -audiodev help
du -sh "$PAQ"
ls "$PAQ" | head -60

#!/usr/bin/env bash
# Arma el motor QEMU que va dentro de Andromeda Capsule para Linux (x86_64).
#
# Se corre como root en un contenedor de Ubuntu 22.04, para que funcione en cualquier distribución con glibc 2.35 o
# más nueva; en GitHub lo hace .github/workflows/compilar-escritorio.yml.
# Uso: motor/construir-motor-linux.sh <carpeta de trabajo>
#
# Qué deja en <carpeta de trabajo>/listo/motor:
#   bin/         qemu-system-x86_64, qemu-img y swtpm (el TPM 2.0 de las cápsulas de Windows 11)
#   lib/         sus bibliotecas; lib/qemu/, los módulos de sonido y de aceleración 3D (se cargan solo si se usan)
#   share/qemu/  lo que QEMU necesita de pc-bios (ROM de video y teclado)
#   firmware/    OVMF de Debian (UEFI)
#   LICENCIAS/ y FUENTES.txt   de dónde sale el código de cada pieza (GPL)
#   motor.json   versión del paquete
#
# QEMU se compila solo para x86_64, con KVM, VNC, red de usuario (slirp), sonido (PulseAudio y ALSA; PipeWire atiende
# el de PulseAudio), el portapapeles (vdagent) y VirGL para la aceleración 3D. Los controladores de video (libEGL,
# libgbm y Mesa) no van dentro: son siempre los de la computadora.
set -euo pipefail

VERSION_QEMU=11.2.0
REVISION=1

AQUI="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$1"
TRABAJO="$(cd "$1" && pwd)"
PAQ="$TRABAJO/listo/motor"
rm -rf "$PAQ" "$TRABAJO/prefijo"
mkdir -p "$PAQ/bin" "$PAQ/lib/qemu" "$PAQ/share/qemu/keymaps" "$PAQ/firmware" "$PAQ/LICENCIAS"

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends build-essential ca-certificates curl xz-utils python3 python3-pip python3-venv ninja-build \
  pkg-config flex bison patchelf file libglib2.0-dev libpixman-1-dev libslirp-dev libpulse-dev libasound2-dev \
  libvirglrenderer-dev libepoxy-dev libgbm-dev libegl-dev libjpeg-dev libzstd-dev libspice-protocol-dev libseccomp-dev libfdt-dev git \
  zlib1g-dev swtpm swtpm-tools > "$TRABAJO/apt.log" 2>&1 || { tail -40 "$TRABAJO/apt.log"; exit 1; }

echo "== Fuente de QEMU $VERSION_QEMU"
URL_QEMU="https://download.qemu.org/qemu-$VERSION_QEMU.tar.xz"
[ -f "$TRABAJO/qemu.tar.xz" ] || curl -fsSL --retry 5 -o "$TRABAJO/qemu.tar.xz" "$URL_QEMU"
SHA_REAL="$(sha256sum "$TRABAJO/qemu.tar.xz" | cut -d' ' -f1)"
[ "$SHA_REAL" = "$(cat "$AQUI/qemu.sha256")" ] || { echo "La fuente de QEMU no coincide con motor/qemu.sha256"; exit 1; }
rm -rf "$TRABAJO/qemu"
mkdir -p "$TRABAJO/qemu/build"
tar xf "$TRABAJO/qemu.tar.xz" -C "$TRABAJO/qemu" --strip-components=1 --exclude='*/roms/*'
for parche in "$AQUI"/parches/*.patch; do echo "Parche: $(basename "$parche")"; patch -d "$TRABAJO/qemu" -p1 < "$parche"; done

OPCIONES=(
  --target-list=x86_64-softmmu --without-default-features --enable-system --enable-tools --enable-modules
  --enable-kvm --enable-tcg --enable-pixman --enable-slirp --enable-vnc --enable-vnc-jpeg --enable-zstd
  --enable-spice-protocol --enable-pa --enable-alsa --enable-tpm --enable-opengl --enable-virglrenderer --enable-seccomp
  --enable-vhost-kernel --enable-vhost-net --enable-vdi --enable-vmdk --enable-vhdx --enable-vpc
  --disable-docs --disable-werror --disable-debug-info
)
echo "== Configurar"
# QEMU 11.2 pide Python 3.12 para compilarse y Ubuntu 22.04 trae 3.10: uv baja uno aparte, solo para esto.
python3 -m pip install -q uv 2>/dev/null
export UV_PYTHON_INSTALL_DIR="$TRABAJO/python"
uv python install -q 3.12
PYTHON="$(uv python find 3.12)"
"$PYTHON" --version
cd "$TRABAJO/qemu/build"
../configure --python="$PYTHON" --prefix="$TRABAJO/prefijo" --libexecdir=lib/qemu "${OPCIONES[@]}" > "$TRABAJO/configurar.log" 2>&1 \
  || { tail -60 "$TRABAJO/configurar.log"; exit 1; }
grep -E "KVM support|VNC support|VirGL support|slirp support|PulseAudio|ALSA support|spice protocol|TPM support" "$TRABAJO/configurar.log" || true
echo "== Compilar"
ninja > "$TRABAJO/compilar.log" 2>&1 || { tail -80 "$TRABAJO/compilar.log"; exit 1; }
tail -1 "$TRABAJO/compilar.log"
ninja install > "$TRABAJO/instalar.log" 2>&1 || { tail -40 "$TRABAJO/instalar.log"; exit 1; }

echo "== Armar el paquete"
PRE="$TRABAJO/prefijo"
cp "$PRE/bin/qemu-system-x86_64" "$PRE/bin/qemu-img" "$PAQ/bin/"
cp "$(command -v swtpm)" "$PAQ/bin/"
MODULOS="$(find "$PRE" -name 'audio-pa.so' -printf '%h' | head -1)"
[ -n "$MODULOS" ] || { echo "No aparecieron los módulos de QEMU"; exit 1; }
cp "$MODULOS"/*.so "$PAQ/lib/qemu/"
for f in vgabios-virtio.bin vgabios-stdvga.bin vgabios-ramfb.bin kvmvapic.bin linuxboot_dma.bin bios-256k.bin efi-virtio.rom efi-e1000e.rom; do
  cp "$PRE/share/qemu/$f" "$PAQ/share/qemu/"
done
cp "$PRE/share/qemu/keymaps/en-us" "$PAQ/share/qemu/keymaps/"

# Las bibliotecas que no son del sistema base: todo menos glibc, los controladores de video y los servicios de sonido,
# que tienen que ser los de la computadora donde corre.
DEL_SISTEMA='^(ld-linux.*|libc|libm|libdl|libpthread|librt|libresolv|libutil|libnss_.*|libEGL|libGL|libGLX|libGLdispatch|libgbm|libdrm|libpulse|libpulsecommon.*|libasound|libX.*|libxcb.*|libwayland.*|libdbus-1|libsystemd)\.so'
copiar_bibliotecas() {
  ldd "$1" | awk '/=> \//{print $3}' | while read -r lib; do
    nombre="$(basename "$lib")"
    if ! [[ "$nombre" =~ $DEL_SISTEMA ]] && [ ! -e "$PAQ/lib/$nombre" ]; then
      cp -L "$lib" "$PAQ/lib/$nombre"
      dpkg -S "$(readlink -f "$lib")" 2>/dev/null | cut -d: -f1 >> "$TRABAJO/duenos.txt" || true
    fi
  done
}
echo swtpm > "$TRABAJO/duenos.txt"
copiar_bibliotecas "$PAQ/bin/qemu-system-x86_64"
copiar_bibliotecas "$PAQ/bin/qemu-img"
copiar_bibliotecas "$PAQ/bin/swtpm"
# De los módulos, solo VirGL trae algo propio (libvirglrenderer y libepoxy).
copiar_bibliotecas "$PAQ/lib/qemu/hw-display-virtio-gpu-gl.so"
for f in "$PAQ"/bin/*; do strip --strip-unneeded "$f"; patchelf --set-rpath '$ORIGIN/../lib' "$f"; done
for f in "$PAQ"/lib/*.so*; do strip --strip-unneeded "$f"; patchelf --set-rpath '$ORIGIN' "$f"; done
for f in "$PAQ"/lib/qemu/*.so; do strip --strip-unneeded "$f"; patchelf --set-rpath '$ORIGIN/..' "$f"; done
python3 -I "$AQUI/../../qemu/firmware.py" "$PAQ/firmware" linux windows11

echo "== Licencias y fuentes"
cp "$TRABAJO/qemu/COPYING" "$PAQ/LICENCIAS/qemu-GPL-2.0.txt"
cp "$TRABAJO/qemu/COPYING.LIB" "$PAQ/LICENCIAS/qemu-LGPL-2.1.txt"
mv "$PAQ"/firmware/ovmf-*-licencia.txt "$PAQ/LICENCIAS/"
sort -u -o "$TRABAJO/duenos.txt" "$TRABAJO/duenos.txt"
while read -r paquete; do
  [ -f "/usr/share/doc/$paquete/copyright" ] && cp -L "/usr/share/doc/$paquete/copyright" "$PAQ/LICENCIAS/$paquete.txt"
done < "$TRABAJO/duenos.txt" || true
{
  echo "Motor QEMU de Andromeda Capsule para Linux, paquete $VERSION_QEMU-$REVISION"
  echo
  echo "QEMU $VERSION_QEMU (GPL-2.0): $URL_QEMU"
  echo "  sha256 $SHA_REAL"
  echo "  opciones: ${OPCIONES[*]}"
  echo "  cambios en el código (escritorio/motor/parches): $(cd "$AQUI/parches" && ls | tr '\n' ' ')"
  echo
  echo "Firmware UEFI (paquete ovmf de Debian, EDK2, BSD-2-Clause-Patent)"
  cat "$PAQ/firmware/firmware.txt"
  echo
  echo "Bibliotecas y swtpm de Ubuntu 22.04; la fuente de cada uno está en https://packages.ubuntu.com/source/jammy/<paquete>"
  while read -r paquete; do dpkg-query -W -f '  ${Package} ${Version} (fuente: ${source:Package})\n' "$paquete" 2>/dev/null || true; done < "$TRABAJO/duenos.txt"
  echo
  echo "Este paquete se armó con escritorio/motor/construir-motor-linux.sh, en la repo andrefgv97/andromeda-capsule."
} > "$PAQ/FUENTES.txt"
rm -f "$PAQ/firmware/firmware.txt"
printf '{"version": "%s-%s", "qemu": "%s", "sistema": "linux"}\n' "$VERSION_QEMU" "$REVISION" "$VERSION_QEMU" > "$PAQ/motor.json"

echo "== Pruebas"
# QEMU busca sus módulos en la carpeta donde se instaló; la app le dice dónde quedaron en el paquete.
export QEMU_MODULE_DIR="$PAQ/lib/qemu"
"$PAQ/bin/qemu-system-x86_64" --version | head -1
"$PAQ/bin/qemu-system-x86_64" -accel help
"$PAQ/bin/qemu-system-x86_64" -chardev help | grep qemu-vdagent || { echo "Falta qemu-vdagent"; exit 1; }
"$PAQ/bin/qemu-system-x86_64" -device help 2>&1 | grep '"virtio-vga' || true
"$PAQ/bin/qemu-system-x86_64" -device help 2>&1 | grep '"virtio-vga-gl"' > /dev/null || { echo "Falta virtio-vga-gl"; exit 1; }
"$PAQ/bin/qemu-system-x86_64" -audiodev help
"$PAQ/bin/qemu-img" --version | head -1
"$PAQ/bin/swtpm" socket --tpm2 --print-capabilities
python3 -I "$AQUI/../../qemu/probar-arranque-seguro.py" "$PAQ/bin/qemu-system-x86_64" "$PAQ/share/qemu" \
  "$PAQ/firmware/ovmf-windows11-codigo.fd" "$PAQ/firmware/ovmf-windows11-variables.fd"
ldd "$PAQ/bin/qemu-system-x86_64" | grep "not found" && exit 1
echo "Bibliotecas que pone el sistema:"
ldd "$PAQ/bin/qemu-system-x86_64" "$PAQ"/lib/qemu/*.so | awk '/=> \//{print $3}' | grep -v "$PAQ" | sort -u | tr '\n' ' '
echo
du -sh "$PAQ"
find "$PAQ" -maxdepth 3 -type f -printf '%s %P\n' | sort -rn | head -25

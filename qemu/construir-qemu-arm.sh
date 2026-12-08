#!/bin/bash
# Arma el paquete QEMU que Andromeda Capsule descarga, la primera vez que hace falta, en una Mac con Apple Silicon
# para las cápsulas de Windows 11 para ARM: QEMU (solo aarch64, con el hipervisor de Apple y su propia ventana),
# swtpm (el TPM 2.0 que pide Windows 11) y el firmware UEFI de ARM (AAVMF) capaz de Secure Boot, con sus
# bibliotecas dentro y firmado. Es el hermano de qemu/construir-qemu.sh (el de Mac con Intel).
#
#   qemu/construir-qemu-arm.sh [carpeta de trabajo]      (por omisión: build-qemu-arm)
#
# Deja en <carpeta>/listo:
#   Andromeda-Capsule-QEMU-arm64.zip    la carpeta QEMU/ con Windows.app (QEMU con nombre e ícono propios en el
#                                       Dock), bin/ (qemu-img y swtpm), lib/, share/, LICENCIAS/ y FUENTES.txt
#   qemu.json                           archivo, sha256, tamaño y versión del paquete (la app los lleva dentro)
#
# De dónde sale cada pieza:
#   QEMU      fuente oficial (download.qemu.org), compilado aquí con lo mínimo: aarch64, HVF, Cocoa, red de usuario
#             (libslirp), audio de macOS, TPM, qemu-img y el portapapeles con Windows (qemu-vdagent, que solo usa
#             los encabezados de spice-protocol: no lleva el servidor SPICE).
#   swtpm     Homebrew (con libtpms, glib, json-glib…).
#   firmware  AAVMF_CODE (el que admite Secure Boot) y AAVMF_VARS*.fd del paquete «qemu-efi-aarch64» de Debian
#             estable, verificado con el índice de paquetes de Debian.
#   bibliotecas de Homebrew (glib, pixman, libslirp…), copiadas al paquete con rutas @executable_path/@loader_path.
set -euo pipefail
cd "$(dirname "$0")/.."
RAIZ="$(pwd)"

SALIDA="${1:-build-qemu-arm}"
VERSION_QEMU="10.2.1"
URL_QEMU="https://download.qemu.org/qemu-${VERSION_QEMU}.tar.xz"
# Sube cuando cambie el paquete aunque QEMU sea el mismo.
REVISION="1"
VERSION_PAQUETE="${VERSION_QEMU}-arm${REVISION}"
DEBIAN="trixie"
ARCHIVO="Andromeda-Capsule-QEMU-arm64.zip"
# QEMU va dentro de una app para que macOS le dé nombre, ícono y un identificador propio (con él se le puede pedir
# a la Touch Bar que muestre F1–F12 mientras se usa Windows).
ID_VENTANA="com.andromedaphantom.capsule.windows"

if [ "$(uname -m)" != "arm64" ]; then
  echo "Este paquete es para Mac con Apple Silicon y se arma en una de ellas."
  exit 1
fi

mkdir -p "$SALIDA"
SALIDA="$(cd "$SALIDA" && pwd)"
TRABAJO="$SALIDA/trabajo"
PREFIJO="$SALIDA/prefijo"
PAQ="$SALIDA/QEMU"
LISTO="$SALIDA/listo"
rm -rf "$PAQ" "$LISTO" "$PREFIJO"
APP="$PAQ/Windows.app"
QEMU_APP="$APP/Contents/MacOS/qemu-system-aarch64"
mkdir -p "$TRABAJO" "$PREFIJO" "$PAQ/bin" "$PAQ/lib" "$PAQ/share/qemu" "$PAQ/share/aavmf" "$PAQ/LICENCIAS" "$LISTO" \
  "$APP/Contents/MacOS" "$APP/Contents/Resources"

# --- Primero lo que se descarga, para fallar pronto si algo cambió de lugar: la fuente de QEMU y el firmware.
FUENTE="$TRABAJO/qemu-$VERSION_QEMU"
if [ ! -d "$FUENTE" ]; then
  curl -fsSL --retry 3 -o "$TRABAJO/qemu.tar.xz" "$URL_QEMU"
  tar -xf "$TRABAJO/qemu.tar.xz" -C "$TRABAJO"
fi
SHA_QEMU="$(shasum -a 256 "$TRABAJO/qemu.tar.xz" | awk '{print $1}')"
echo "QEMU $VERSION_QEMU · sha256 $SHA_QEMU"
# --- Firmware UEFI de Debian para ARM (AAVMF): el que admite Secure Boot, con las variables vacías (Secure Boot
#     disponible pero apagado), como en Intel. Se toma del índice de Debian, se comprueba con su sha256 y se saca del
#     .deb aquí mismo (ar + tar.xz en Python), sin depender del ar ni del tar de macOS.
python3 -I - "$TRABAJO" "$DEBIAN" "$PAQ" <<'PY'
import hashlib, io, lzma, os, sys, tarfile, urllib.request
trabajo, debian, paquete = sys.argv[1:4]
base = "https://deb.debian.org/debian/"
if os.environ.get("AAVMF_DEB"):
    # Solo para probar este paso a mano con un .deb ya descargado.
    datos = open(os.environ["AAVMF_DEB"], "rb").read()
    campos = {"Version": "local", "Filename": os.environ["AAVMF_DEB"], "SHA256": hashlib.sha256(datos).hexdigest()}
else:
    indice = lzma.decompress(urllib.request.urlopen(f"{base}dists/{debian}/main/binary-all/Packages.xz", timeout=60).read()).decode()
    for bloque in indice.split("\n\n"):
        campos = {}
        for linea in bloque.splitlines():
            if ":" in linea and not linea.startswith(" "):
                clave, valor = linea.split(":", 1)
                campos[clave.strip()] = valor.strip()
        if campos.get("Package") == "qemu-efi-aarch64":
            break
    else:
        sys.exit("No encontré el paquete qemu-efi-aarch64 en el índice de Debian.")
    datos = urllib.request.urlopen(base + campos["Filename"], timeout=120).read()
    if hashlib.sha256(datos).hexdigest() != campos["SHA256"]:
        sys.exit("El paquete qemu-efi-aarch64 no coincide con el sha256 del índice de Debian.")
open(f"{trabajo}/aavmf.txt", "w").write(f'{campos["Version"]} {base}{campos["Filename"]} sha256 {campos["SHA256"]}\n')
print("AAVMF de Debian:", campos["Version"])

# Un .deb es un archivo «ar»: debian-binary, control.tar.* y data.tar.* (en Debian, xz).
if datos[:8] != b"!<arch>\n":
    sys.exit("El paquete qemu-efi-aarch64 no tiene forma de .deb.")
pos, contenido = 8, None
while pos + 60 <= len(datos):
    cabecera = datos[pos:pos + 60]
    nombre = cabecera[:16].decode("ascii", "replace").strip().rstrip("/")
    tamano = int(cabecera[48:58].decode("ascii").strip())
    if nombre.startswith("data.tar"):
        contenido = datos[pos + 60:pos + 60 + tamano]
        break
    pos += 60 + tamano + (tamano & 1)
if contenido is None:
    sys.exit("El .deb de qemu-efi-aarch64 no trae data.tar.")
tar = tarfile.open(fileobj=io.BytesIO(contenido), mode="r:*")

def leer(*rutas):
    """El primero que exista, siguiendo los enlaces simbólicos de dentro del paquete."""
    for ruta in rutas:
        for nombre in ("./" + ruta, ruta):
            try:
                miembro = tar.getmember(nombre)
            except KeyError:
                continue
            archivo = tar.extractfile(miembro)
            if archivo is not None:
                return ruta, archivo.read()
    sys.exit("Al firmware de Debian le falta " + " o ".join(rutas))

# El código que admite Secure Boot (en Debian, AAVMF_CODE.secboot.fd; AAVMF_CODE.fd apunta al que no lo admite).
copias = [
    (("usr/share/AAVMF/AAVMF_CODE.secboot.fd", "usr/share/AAVMF/AAVMF_CODE.ms.fd"), "share/aavmf/AAVMF_CODE.fd"),
    (("usr/share/AAVMF/AAVMF_VARS.fd",), "share/aavmf/AAVMF_VARS.fd"),
    (("usr/share/AAVMF/AAVMF_VARS.ms.fd",), "share/aavmf/AAVMF_VARS.ms.fd"),
    (("usr/share/doc/qemu-efi-aarch64/copyright",), "LICENCIAS/aavmf-debian.txt"),
]
for origenes, destino in copias:
    origen, bytes_ = leer(*origenes)
    ruta = os.path.join(paquete, destino)
    os.makedirs(os.path.dirname(ruta), exist_ok=True)
    open(ruta, "wb").write(bytes_)
    print(f"{destino} <- {origen} ({len(bytes_)} bytes)")
# La máquina «virt» de QEMU pide memorias flash de 64 MiB exactos.
for fd in ("AAVMF_CODE.fd", "AAVMF_VARS.fd"):
    tamano = os.path.getsize(os.path.join(paquete, "share/aavmf", fd))
    if tamano != 64 * 1024 * 1024:
        sys.exit(f"{fd} mide {tamano} bytes y QEMU espera 64 MiB.")
PY
ls -l "$PAQ/share/aavmf"

# --- Herramientas y bibliotecas de Homebrew. Desde septiembre de 2026 Homebrew ya no hace botellas nuevas para
#     Intel; en Apple Silicon todo sale en botellas.
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1
BREW="$(brew --prefix)"
for formula in pkgconf ninja meson glib pixman libslirp dtc swtpm spice-protocol; do
  if ! brew list --versions "$formula" > /dev/null 2>&1; then
    echo "Instalando ${formula}…"
    brew install "$formula"
  fi
done
export PATH="$BREW/bin:$PATH"
# spice-protocol (solo encabezados) deja su .pc en share/pkgconfig.
export PKG_CONFIG_PATH="$BREW/lib/pkgconfig:$BREW/share/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
echo "Homebrew: $(brew list --versions glib pixman libslirp dtc swtpm spice-protocol | tr '\n' ' ')"

# --- QEMU desde su fuente oficial. Con espacio de sobra en los encabezados para cambiar las rutas de sus
#     bibliotecas más abajo (install_name_tool).
OPCIONES_QEMU=(
  --prefix="$PREFIJO" --target-list=aarch64-softmmu --extra-ldflags=-Wl,-headerpad_max_install_names
  --enable-hvf --enable-cocoa --enable-slirp --enable-tools --enable-coreaudio --enable-spice-protocol
  --disable-docs --disable-gettext --disable-guest-agent --disable-gnutls --disable-nettle --disable-gcrypt
  --disable-curl --disable-libssh --disable-capstone --disable-sdl --disable-gtk --disable-vnc --disable-spice
  --disable-libusb --disable-usb-redir --disable-smartcard --disable-snappy --disable-lzo --disable-zstd
  --disable-bzip2 --disable-curses --disable-opengl --disable-dbus-display --disable-png --disable-xkbcommon
)
(
  cd "$FUENTE"
  rm -rf build
  ./configure "${OPCIONES_QEMU[@]}"
  make -j"$(sysctl -n hw.ncpu)"
  make install
)

cp "$PREFIJO/bin/qemu-img" "$PAQ/bin/"
cp "$(brew --prefix swtpm)/bin/swtpm" "$PAQ/bin/"
cp "$PREFIJO/bin/qemu-system-aarch64" "$QEMU_APP"
chmod u+w "$PAQ"/bin/* "$QEMU_APP"
cp qemu/Windows.icns "$APP/Contents/Resources/Windows.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>es</string>
	<key>CFBundleDisplayName</key>
	<string>Windows</string>
	<key>CFBundleExecutable</key>
	<string>qemu-system-aarch64</string>
	<key>CFBundleIconFile</key>
	<string>Windows</string>
	<key>CFBundleIdentifier</key>
	<string>${ID_VENTANA}</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>Windows</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION_QEMU}</string>
	<key>CFBundleVersion</key>
	<string>${VERSION_PAQUETE}</string>
	<key>LSMinimumSystemVersion</key>
	<string>15.0</string>
	<key>NSHighResolutionCapable</key>
	<true/>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist"
# En ARM, el firmware AAVMF trae sus propios controladores: QEMU no necesita ROMs (solo los mapas de teclado).
[ -d "$PREFIJO/share/qemu/keymaps" ] && cp -R "$PREFIJO/share/qemu/keymaps" "$PAQ/share/qemu/"

# --- Bibliotecas: copia a lib/ las de Homebrew de las que dependen los programas (y las de esas) y cambia cada
#     referencia: los programas de bin/ las buscan en @loader_path/../lib; QEMU, dentro de Windows.app, tres
#     carpetas más arriba; las bibliotecas, a su lado.
encontrar() {
  local ruta="$1" nombre carpeta
  nombre="$(basename "$ruta")"
  if [ -f "$ruta" ]; then
    echo "$ruta"
    return 0
  fi
  for carpeta in "$BREW/lib" "$BREW"/opt/*/lib "$BREW"/opt/*/lib/*; do
    if [ -f "$carpeta/$nombre" ]; then
      echo "$carpeta/$nombre"
      return 0
    fi
  done
  return 1
}

FORMULAS=()
cambio=1
while [ "$cambio" -eq 1 ]; do
  cambio=0
  for archivo in "$PAQ"/bin/* "$QEMU_APP" "$PAQ"/lib/*.dylib; do
    [ -f "$archivo" ] || continue
    if [[ "$archivo" == *.dylib ]]; then
      prefijo="@loader_path"
      propio="$(otool -D "$archivo" | tail -n +2 | head -1)"
    elif [ "$archivo" = "$QEMU_APP" ]; then
      prefijo="@loader_path/../../../lib"
      propio=""
    else
      prefijo="@loader_path/../lib"
      propio=""
    fi
    while read -r dep; do
      [ -z "$dep" ] && continue
      [ "$dep" = "$propio" ] && continue
      case "$dep" in
        "$BREW"/*|/usr/local/*|/opt/homebrew/*|@rpath/*) ;;
        *) continue ;;
      esac
      nombre="$(basename "$dep")"
      if [ ! -f "$PAQ/lib/$nombre" ]; then
        if ! origen="$(encontrar "$dep")"; then
          echo "No encuentro $dep (la pide $(basename "$archivo"))."
          exit 1
        fi
        cp -L "$origen" "$PAQ/lib/$nombre"
        chmod u+w "$PAQ/lib/$nombre"
        install_name_tool -id "@loader_path/$nombre" "$PAQ/lib/$nombre"
        real="$(python3 -I -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$origen")"
        case "$real" in
          "$BREW"/Cellar/*) FORMULAS+=("$(echo "${real#"$BREW"/Cellar/}" | cut -d/ -f1)") ;;
        esac
        echo "Incluida: $nombre"
        cambio=1
      fi
      install_name_tool -change "$dep" "$prefijo/$nombre" "$archivo"
    done < <(otool -L "$archivo" | tail -n +2 | awk '{print $1}')
  done
done

# --- Firmas: las bibliotecas y los programas, ad hoc; QEMU, con el permiso de Hypervisor.framework.
for dylib in "$PAQ"/lib/*.dylib; do
  codesign --force --sign - "$dylib"
done
codesign --force --sign - "$PAQ/bin/qemu-img"
codesign --force --sign - "$PAQ/bin/swtpm"
# La app se firma entera (sella su Info.plist y su ícono); su programa lleva el permiso del hipervisor.
codesign --force --sign - --entitlements qemu/hypervisor.entitlements "$APP"
for archivo in "$PAQ"/bin/* "$PAQ"/lib/*.dylib; do
  codesign --verify --strict "$archivo"
done
codesign --verify --strict --deep "$APP"
codesign -d --entitlements - "$APP" 2> /dev/null | grep -q "com.apple.security.hypervisor"
echo "Dependencias del paquete:"
for archivo in "$PAQ"/bin/* "$QEMU_APP" "$PAQ"/lib/*.dylib; do
  otool -L "$archivo"
done

# --- Licencias y fuentes (QEMU es GPL-2.0: el paquete dice de dónde sale el código exacto de cada pieza).
cp "$FUENTE/COPYING" "$PAQ/LICENCIAS/qemu-COPYING.txt"
cp "$FUENTE/COPYING.LIB" "$PAQ/LICENCIAS/qemu-COPYING.LIB.txt"
[ -f "$FUENTE/LICENSE" ] && cp "$FUENTE/LICENSE" "$PAQ/LICENCIAS/qemu-LICENSE.txt"
FORMULAS+=(swtpm spice-protocol)
LISTA_FORMULAS="$(printf '%s\n' "${FORMULAS[@]}" | sort -u | tr '\n' ' ')"
for formula in $LISTA_FORMULAS; do
  keg="$(brew --prefix "$formula" 2> /dev/null || true)"
  [ -n "$keg" ] || continue
  { find -L "$keg/" -maxdepth 1 -type f \( -iname "LICENSE*" -o -iname "COPYING*" -o -iname "NOTICE*" \) 2> /dev/null || true; } | \
    while read -r licencia; do
      cp "$licencia" "$PAQ/LICENCIAS/$formula-$(basename "$licencia").txt"
    done
done
python3 -I - "$PAQ/FUENTES.txt" "$VERSION_QEMU" "$URL_QEMU" "$SHA_QEMU" "$TRABAJO/aavmf.txt" "${OPCIONES_QEMU[*]}" $LISTA_FORMULAS <<'PY'
import json, subprocess, sys
destino, version, url, sha, ovmf, opciones, *formulas = sys.argv[1:]
lineas = [
    "Paquete QEMU de Andromeda Capsule (Mac con Apple Silicon, Windows para ARM)",
    "",
    "Este paquete se armó con qemu/construir-qemu-arm.sh, en la repo andrefgv97/andromeda-capsule.",
    "QEMU se distribuye bajo la GPL-2.0; el código exacto de cada pieza está en estas fuentes:",
    "",
    f"QEMU {version}",
    f"  {url}",
    f"  sha256 {sha}",
    f"  configure {opciones}",
    "",
    "Firmware UEFI (paquete qemu-efi-aarch64 de Debian, EDK2, BSD-2-Clause-Patent)",
    "  " + open(ovmf).read().strip(),
    "",
    "Bibliotecas y swtpm (Homebrew, sin cambios):",
]
info = json.loads(subprocess.run(["brew", "info", "--json=v2", *formulas], capture_output=True, text=True, check=True).stdout)
for formula in info["formulae"]:
    fuente = formula.get("urls", {}).get("stable", {}).get("url", "")
    lineas.append(f"  {formula['name']} {formula['versions']['stable']} · {formula.get('license') or '?'} · {fuente}")
open(destino, "w").write("\n".join(lineas) + "\n")
print("\n".join(lineas))
PY
printf '{"version": "%s", "qemu": "%s", "aavmf": "%s"}\n' "$VERSION_PAQUETE" "$VERSION_QEMU" \
  "$(cut -d' ' -f1 "$TRABAJO/aavmf.txt")" > "$PAQ/paquete.json"

# --- Pruebas: los programas abren con sus bibliotecas, y QEMU arranca el firmware con TPM, NVMe, red, video, sonido
#     USB y el canal del portapapeles.
#     En los Mac de GitHub no hay hipervisor, así que el arranque de prueba usa el emulador (TCG).
"$QEMU_APP" --version
# El portapapeles con Windows necesita el chardev qemu-vdagent (sale solo si QEMU encontró spice-protocol).
# En aarch64 no hay máquina por omisión: sin «-machine none», QEMU se niega antes de listar.
CHARDEVS="$("$QEMU_APP" -machine none -chardev help 2>&1 || true)"
echo "$CHARDEVS"
if [[ "$CHARDEVS" != *qemu-vdagent* ]]; then
  echo "QEMU salió sin qemu-vdagent: Windows no podría compartir el portapapeles. Revisa spice-protocol."
  exit 1
fi
"$PAQ/bin/qemu-img" --version
"$PAQ/bin/swtpm" socket --print-capabilities
PRUEBA="$(mktemp -d /tmp/aqp.XXXX)"
"$PAQ/bin/qemu-img" create -f raw "$PRUEBA/disco.img" 1G > /dev/null
cp "$PAQ/share/aavmf/AAVMF_VARS.fd" "$PRUEBA/vars.fd"
mkdir -p "$PRUEBA/tpm"
"$PAQ/bin/swtpm" socket --tpm2 --tpmstate dir="$PRUEBA/tpm" --ctrl type=unixio,path="$PRUEBA/tpm.sock" \
  --log file="$PRUEBA/swtpm.log" --terminate &
SWTPM=$!
for _ in $(seq 1 50); do
  [ -S "$PRUEBA/tpm.sock" ] && break
  sleep 0.1
done
# El equipo de una cápsula de Windows para ARM, con el emulador (los Mac de GitHub no tienen hipervisor).
"$QEMU_APP" -L "$PAQ/share/qemu" -machine virt,gic-version=3 -accel tcg -cpu max -m 1024 \
  -drive if=pflash,format=raw,unit=0,readonly=on,file="$PAQ/share/aavmf/AAVMF_CODE.fd" \
  -drive if=pflash,format=raw,unit=1,file="$PRUEBA/vars.fd" \
  -drive if=none,id=disco,file="$PRUEBA/disco.img",format=raw -device nvme,drive=disco,serial=prueba \
  -device qemu-xhci,id=xhci -device usb-kbd,bus=xhci.0 -device usb-tablet,bus=xhci.0 -device ramfb \
  -netdev user,id=red -device virtio-net-pci,netdev=red,romfile= \
  -audiodev none,id=sonido -device usb-audio,audiodev=sonido,bus=xhci.0 \
  -chardev socket,id=chrtpm,path="$PRUEBA/tpm.sock" -tpmdev emulator,id=tpm0,chardev=chrtpm -device tpm-tis-device,tpmdev=tpm0 \
  -device virtio-serial-pci,id=serie -chardev qemu-vdagent,id=vdagent,name=vdagent,clipboard=on,mouse=off \
  -device virtserialport,bus=serie.0,chardev=vdagent,name=com.redhat.spice.0 \
  -display none -serial file:"$PRUEBA/serie.log" -monitor none &
QEMU=$!
sleep 90
if kill -0 "$QEMU" 2> /dev/null; then
  echo "QEMU sigue corriendo tras un minuto y medio de arranque de prueba."
  kill "$QEMU"
  wait "$QEMU" 2> /dev/null || true
else
  wait "$QEMU" || { echo "QEMU se cerró durante el arranque de prueba."; cat "$PRUEBA/serie.log" || true; exit 1; }
fi
kill "$SWTPM" 2> /dev/null || true
echo "--- Consola del firmware (serie):"
tr -d '\r' < "$PRUEBA/serie.log" | perl -pe 's/\e\[[0-9;?]*[A-Za-z]//g' | tail -40
if ! grep -q -E "BdsDxe|Shell|UEFI" "$PRUEBA/serie.log"; then
  echo "::warning title=Firmware sin mensajes::El firmware no escribió nada reconocible en la consola serie."
fi
rm -rf "$PRUEBA"

# --- Zip y datos para la app.
rm -f "$LISTO/$ARCHIVO"
(cd "$SALIDA" && ditto -c -k --keepParent QEMU "$LISTO/$ARCHIVO")
SHA_ZIP="$(shasum -a 256 "$LISTO/$ARCHIVO" | awk '{print $1}')"
TAMANO="$(stat -f %z "$LISTO/$ARCHIVO")"
printf '{"archivo": "%s", "sha256": "%s", "tamano": %s, "version": "%s"}\n' \
  "$ARCHIVO" "$SHA_ZIP" "$TAMANO" "$VERSION_PAQUETE" > "$LISTO/qemu.json"
cat "$LISTO/qemu.json"
echo "Paquete: $(du -sh "$PAQ" | cut -f1) sin comprimir, $(du -h "$LISTO/$ARCHIVO" | cut -f1) en zip."
cd "$RAIZ"

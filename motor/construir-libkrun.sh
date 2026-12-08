#!/bin/bash
# Compila libkrun para Mac con Apple Silicon y junta en una carpeta todo lo que el motor GPU necesita:
# la biblioteca, las bibliotecas de las que depende, el firmware EFI y sus licencias.
#
#   motor/construir-libkrun.sh [carpeta de salida]      (por omisión: build-motor/libkrun)
#
# Todo lo que entra está fijado y se verifica:
#   libkrun    v1.19.8, commit c4d283c2 (github.com/containers/libkrun), con GPU, discos, red y entrada
#              (teclado y ratón virtio). Sin el programa init propio de libkrun: el motor arranca el Linux
#              instalado en el disco con su propio firmware EFI, así que no hace falta.
#   firmware   KRUN_EFI.silent.fd (EDK2) de krunkit v1.3.2, commit a096d4aa, sha256 9ba725c2…
#   Homebrew   virglrenderer-krun (con Venus, del tap slp/krun), libepoxy y molten-vk
#   Rust       1.90.0 (rustup)
#
# Salida:
#   lib/libkrun.1.dylib     nombre @rpath/libkrun.1.dylib; sus dependencias viven a su lado (@loader_path)
#   lib/*.dylib             todas firmadas ad hoc
#   include/                libkrun.h, libkrun_display.h, libkrun_input.h
#   firmware/KRUN_EFI.silent.fd
#   LICENCIAS/              las licencias de cada pieza
set -euo pipefail
cd "$(dirname "$0")/.."

SALIDA="${1:-build-motor/libkrun}"
REPO_LIBKRUN="https://github.com/containers/libkrun.git"
ETIQUETA_LIBKRUN="v1.19.8"
COMMIT_LIBKRUN="c4d283c233bc0ae1993c289ec2a1b4da2242f1f8"
URL_FIRMWARE="https://raw.githubusercontent.com/containers/krunkit/a096d4aa3dc70fc1b577eaef4829b19abf9fa7ad/edk2/KRUN_EFI.silent.fd"
SHA_FIRMWARE="9ba725c245f634c86d9cc0850ddcb60b7efe05c6abb53f7ebabf9cd0b070d3de"
RUST="1.90.0"
TRABAJO="build-motor/fuente-libkrun"

if [ "$(uname -m)" != "arm64" ]; then
  echo "libkrun solo funciona en Mac con Apple Silicon (Hypervisor.framework en arm64)."
  exit 1
fi

# --- Homebrew: virglrenderer con Venus (trae libepoxy y molten-vk) y pkg-config para encontrarlo.
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1
BREW="$(brew --prefix)"
brew tap slp/krun
for formula in slp/krun/virglrenderer-krun pkgconf; do
  brew list --versions "${formula##*/}" > /dev/null 2>&1 || brew install "$formula"
done
echo "virglrenderer: $(brew list --versions virglrenderer-krun)"

# --- Rust fijo, para que la misma receta dé el mismo resultado.
if ! command -v rustup > /dev/null 2>&1; then
  brew install rustup
  export PATH="$BREW/opt/rustup/bin:$PATH"
fi
rustup toolchain list | grep -q "^$RUST-" || rustup toolchain install "$RUST" --profile minimal
export RUSTUP_TOOLCHAIN="$RUST"
rustc --version

# --- Código de libkrun en la etiqueta fijada.
mkdir -p "$TRABAJO"
if [ ! -d "$TRABAJO/.git" ]; then
  git init -q "$TRABAJO"
  git -C "$TRABAJO" remote add origin "$REPO_LIBKRUN"
fi
if ! git -C "$TRABAJO" cat-file -e "$COMMIT_LIBKRUN^{commit}" 2> /dev/null; then
  git -C "$TRABAJO" fetch -q --depth 1 origin "refs/tags/$ETIQUETA_LIBKRUN:refs/tags/$ETIQUETA_LIBKRUN"
fi
if [ "$(git -C "$TRABAJO" rev-parse "$ETIQUETA_LIBKRUN^{commit}")" != "$COMMIT_LIBKRUN" ]; then
  echo "La etiqueta $ETIQUETA_LIBKRUN de libkrun no apunta al commit esperado. No sigo."
  exit 1
fi
git -C "$TRABAJO" checkout -q -f --detach "$COMMIT_LIBKRUN"

# --- Compilar. Solo el paquete libkrun, sin el init (así no hace falta preparar un sistema Linux para compilarlo).
(
  cd "$TRABAJO"
  export MACOSX_DEPLOYMENT_TARGET=15.0
  export PKG_CONFIG_PATH="$BREW/lib/pkgconfig"
  # pkg-config no repite las carpetas que considera del sistema (como la de Homebrew): el enlazador las recibe aquí.
  export LIBRARY_PATH="$BREW/lib${LIBRARY_PATH:+:$LIBRARY_PATH}"
  # Sin el strip de rustc: con algunos SDK deja la tabla de símbolos mal alineada y dyld rechaza la biblioteca.
  export CARGO_PROFILE_RELEASE_STRIP=false
  cargo build --release -p libkrun --no-default-features --features blk,net,gpu,input
)

# --- Juntar la salida.
rm -rf "$SALIDA"
mkdir -p "$SALIDA/lib" "$SALIDA/include" "$SALIDA/firmware" "$SALIDA/LICENCIAS"
LIB="$(cd "$SALIDA/lib" && pwd)"
cp "$TRABAJO/target/release/libkrun.dylib" "$LIB/libkrun.1.dylib"
chmod u+w "$LIB/libkrun.1.dylib"
install_name_tool -id @rpath/libkrun.1.dylib "$LIB/libkrun.1.dylib"
ln -sf libkrun.1.dylib "$LIB/libkrun.dylib"
cp "$TRABAJO"/include/libkrun.h "$TRABAJO"/include/libkrun_display.h "$TRABAJO"/include/libkrun_input.h "$SALIDA/include/"

# Busca una biblioteca de Homebrew por su ruta o, si viene como @rpath/…, por su nombre.
encontrar() {
  local ruta="$1" nombre
  nombre="$(basename "$ruta")"
  if [ -f "$ruta" ]; then
    echo "$ruta"
    return 0
  fi
  local carpeta
  for carpeta in "$BREW/lib" "$BREW"/opt/*/lib; do
    if [ -f "$carpeta/$nombre" ]; then
      echo "$carpeta/$nombre"
      return 0
    fi
  done
  return 1
}

# Copia a lib/ las bibliotecas de Homebrew de las que depende cada biblioteca de lib/ (y las de esas, hasta
# que no falte ninguna) y cambia cada referencia por @loader_path/<nombre>.
cambio=1
while [ "$cambio" -eq 1 ]; do
  cambio=0
  for dylib in "$LIB"/*.dylib; do
    [ -L "$dylib" ] && continue
    propio="$(otool -D "$dylib" | tail -n +2 | head -1)"
    while read -r dep; do
      [ -z "$dep" ] && continue
      [ "$dep" = "$propio" ] && continue
      case "$dep" in
        "$BREW"/*|/usr/local/*|@rpath/*) ;;
        *) continue ;;
      esac
      nombre="$(basename "$dep")"
      if [ ! -f "$LIB/$nombre" ]; then
        if ! origen="$(encontrar "$dep")"; then
          echo "No encuentro $dep (la pide $(basename "$dylib"))."
          exit 1
        fi
        cp -L "$origen" "$LIB/$nombre"
        chmod u+w "$LIB/$nombre"
        install_name_tool -id "@loader_path/$nombre" "$LIB/$nombre"
        echo "Incluida: $nombre (de $origen)"
        cambio=1
      fi
      install_name_tool -change "$dep" "@loader_path/$nombre" "$dylib"
    done < <(otool -L "$dylib" | tail -n +2 | awk '{print $1}')
  done
done

for dylib in "$LIB"/*.dylib; do
  [ -L "$dylib" ] && continue
  codesign --force --sign - "$dylib"
done
echo "Bibliotecas del motor:"
for dylib in "$LIB"/*.dylib; do
  [ -L "$dylib" ] && continue
  otool -L "$dylib"
done

# --- Firmware EFI (EDK2) que usa krunkit.
curl -fsSL --retry 3 -o "$SALIDA/firmware/KRUN_EFI.silent.fd" "$URL_FIRMWARE"
if [ "$(shasum -a 256 "$SALIDA/firmware/KRUN_EFI.silent.fd" | awk '{print $1}')" != "$SHA_FIRMWARE" ]; then
  echo "El firmware EFI descargado no coincide con el esperado. No sigo."
  exit 1
fi

# --- Licencias.
mkdir -p "$SALIDA/LICENCIAS/libkrun"
cp "$TRABAJO/LICENSE" "$SALIDA/LICENCIAS/libkrun/LICENSE"
for formula in virglrenderer-krun libepoxy molten-vk; do
  keg="$(brew --prefix "$formula")"
  mkdir -p "$SALIDA/LICENCIAS/$formula"
  find -L "$keg/" -maxdepth 1 -type f \( -iname "LICENSE*" -o -iname "COPYING*" -o -iname "NOTICE*" \) \
    -exec cp {} "$SALIDA/LICENCIAS/$formula/" \; 2> /dev/null || true
done
echo "Listo: $SALIDA"

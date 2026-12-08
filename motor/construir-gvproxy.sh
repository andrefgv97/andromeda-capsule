#!/bin/bash
# Compila gvproxy (de gvisor-tap-vsock), la red del motor GPU: hace de enrutador con DHCP y DNS para Linux y sale a
# internet por la red de la Mac. Viaja dentro de «Motor GPU.app» (Contents/MacOS/gvproxy) y el motor lo arranca para
# cada cápsula; libkrun le habla por un socket unixgram, como vfkit y krunkit.
#
#   motor/construir-gvproxy.sh [carpeta de salida]      (por omisión: build-motor/gvproxy)
#
# Fijado y verificado: gvisor-tap-vsock v0.8.9, commit 9cfc86f6 (github.com/containers/gvisor-tap-vsock, Apache-2.0).
# Deja gvproxy (arm64, sin cgo), modulos.txt y LICENCIAS/: la del proyecto y las de cada módulo de Go que entra en el
# programa. Compila con los módulos de su carpeta vendor/, así que no baja nada más que el propio código.
set -euo pipefail
cd "$(dirname "$0")/.."

SALIDA="${1:-build-motor/gvproxy}"
REPO="https://github.com/containers/gvisor-tap-vsock.git"
ETIQUETA="v0.8.9"
COMMIT="9cfc86f66679ef0feed0f20ba1df558fe2bef5c6"
TRABAJO="build-motor/fuente-gvproxy"

if [ "$(uname -m)" != "arm64" ]; then
  echo "gvproxy se compila para el motor GPU, que solo existe en Mac con Apple Silicon."
  exit 1
fi

# --- Go de Homebrew (gvisor-tap-vsock pide Go 1.25 o más nuevo; si hiciera falta otro, Go lo baja solo).
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 HOMEBREW_NO_ENV_HINTS=1
brew list --versions go > /dev/null 2>&1 || brew install go
GO="$(brew --prefix go)/bin/go"
"$GO" version

# --- Código en la etiqueta fijada, comprobando que apunte al commit esperado.
rm -rf "$TRABAJO"
git init -q "$TRABAJO"
git -C "$TRABAJO" remote add origin "$REPO"
git -C "$TRABAJO" fetch -q --depth 1 origin "refs/tags/$ETIQUETA"
git -C "$TRABAJO" checkout -q FETCH_HEAD
REAL="$(git -C "$TRABAJO" rev-parse HEAD)"
if [ "$REAL" != "$COMMIT" ]; then
  echo "La etiqueta $ETIQUETA apunta a $REAL, no a $COMMIT. No sigo."
  exit 1
fi

rm -rf "$SALIDA"
mkdir -p "$SALIDA/LICENCIAS"
SALIDA_ABS="$(cd "$SALIDA" && pwd)"
(
  cd "$TRABAJO"
  # Con sus módulos de vendor/ (los que fija la etiqueta): no se baja nada más.
  export GOFLAGS=-mod=vendor CGO_ENABLED=0 GOOS=darwin GOARCH=arm64
  "$GO" build -trimpath -ldflags "-s -w" -o "$SALIDA_ABS/gvproxy" ./cmd/gvproxy
  cp LICENSE "$SALIDA_ABS/LICENCIAS/gvisor-tap-vsock-LICENSE.txt"
  # Las licencias de los módulos que de verdad entraron en el programa (los que anota el propio gvproxy).
  "$GO" version -m "$SALIDA_ABS/gvproxy" | awk '$1 == "dep" {print $2}' | sort -u > "$SALIDA_ABS/modulos.txt"
  while read -r modulo; do
    nombre="$(echo "$modulo" | tr '/' '_')"
    encontrada=0
    for archivo in "vendor/$modulo"/LICENSE* "vendor/$modulo"/LICENCE* "vendor/$modulo"/COPYING* \
                   "vendor/$modulo"/NOTICE* "vendor/$modulo"/PATENTS*; do
      if [ -f "$archivo" ]; then
        cp "$archivo" "$SALIDA_ABS/LICENCIAS/$nombre-$(basename "$archivo").txt"
        encontrada=1
      fi
    done
    if [ "$encontrada" -eq 0 ]; then
      echo "::warning title=Licencia sin encontrar::$modulo no trae licencia en vendor/$modulo"
    fi
  done < "$SALIDA_ABS/modulos.txt"
  echo "Módulos dentro de gvproxy: $(wc -l < "$SALIDA_ABS/modulos.txt" | tr -d ' ')"
)
# Todo queda escribible, para que la caché de GitHub y la siguiente compilación lo puedan reemplazar.
chmod -R u+w "$SALIDA"
file "$SALIDA/gvproxy"
echo "$ETIQUETA $COMMIT" > "$SALIDA/VERSION"
echo "Listo: $SALIDA/gvproxy ($(du -h "$SALIDA/gvproxy" | cut -f1)), $(ls "$SALIDA/LICENCIAS" | wc -l | tr -d ' ') licencias"

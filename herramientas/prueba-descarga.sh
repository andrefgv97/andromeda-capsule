#!/bin/bash
# Pruebas sin red y sin tocar las descargas del usuario. Solo requiere las herramientas de Apple.
set -euo pipefail
cd "$(dirname "$0")/.."
temporal=$(mktemp -d)
trap 'rm -rf "$temporal"' EXIT
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -parse-as-library \
    Fuentes/DescargaISO.swift herramientas/prueba-descarga.swift \
    -o "$temporal/prueba-descarga"
"$temporal/prueba-descarga"

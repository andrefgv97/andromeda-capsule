#!/usr/bin/env bash
# Sube los instaladores a la Release de su versión, que crea la compilación de Mac (.github/workflows/compilar-mac.yml).
#
#   escritorio/publicar.sh <etiqueta> <archivo>...
#
# Una versión que ya los tiene no se toca: la gente pudo haberla descargado.
set -euo pipefail
etiqueta="$1"; shift
principal="$(basename "$1")"
for intento in $(seq 1 120); do
  if nombres="$(gh release view "$etiqueta" --json assets --jq '.assets[].name' 2>/dev/null)"; then
    if grep -qxF "$principal" <<<"$nombres"; then
      echo "La versión $etiqueta ya tiene $principal. Para publicar otra, sube la versión en Recursos/Info.plist."
      exit 0
    fi
    gh release upload "$etiqueta" "$@"
    echo "Publicado en $etiqueta: $*"
    exit 0
  fi
  [ "$intento" -gt 1 ] || echo "Esperando a que la compilación de Mac cree la versión $etiqueta…"
  sleep 60
done
echo "::error title=Sin Release::La versión $etiqueta no apareció en dos horas."
exit 1

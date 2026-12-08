#!/usr/bin/env python3
"""Mide el ISO de controladores virtio-win de la versión fijada en qemu/virtio-win.txt.

Lo busca en el archivo de versiones de Fedora (archive-virtio, que no cambia), lo descarga una vez y deja en un JSON
su dirección, tamaño y SHA-256. La compilación anota esos datos en Info.plist: la app descarga ese mismo archivo y,
antes de conectarlo a Windows, revisa que llegó completo y sin cambios.

    python3 qemu/medir-virtio-win.py qemu/virtio-win.txt build-qemu/virtio-win.json
"""
import hashlib
import json
import re
import sys
import urllib.request

BASE = "https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/"


def abrir(url, tiempo):
    peticion = urllib.request.Request(url, headers={"User-Agent": "AndromedaCapsule-CI"})
    return urllib.request.urlopen(peticion, timeout=tiempo)


def main():
    archivo_version, destino = sys.argv[1], sys.argv[2]
    version = open(archivo_version, encoding="utf-8").read().split()[0]
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        sys.exit(f"La versión de virtio-win no se entiende: {version!r}")

    # La carpeta de esa versión es virtio-win-<versión>-<revisión>/: se toma la revisión más alta.
    lista = abrir(BASE, 60).read().decode("utf-8", "replace")
    revisiones = [int(r) for r in re.findall(r'href="virtio-win-' + re.escape(version) + r'-(\d+)/"', lista)]
    if not revisiones:
        sys.exit(f"No encontré virtio-win {version} en {BASE}")
    carpeta = f"virtio-win-{version}-{max(revisiones)}/"
    url = f"{BASE}{carpeta}virtio-win-{version}.iso"

    calculo = hashlib.sha256()
    tamano = 0
    with abrir(url, 120) as respuesta:
        esperado = int(respuesta.headers.get("Content-Length") or 0)
        while True:
            bloque = respuesta.read(1 << 20)
            if not bloque:
                break
            calculo.update(bloque)
            tamano += len(bloque)
    if esperado and tamano != esperado:
        sys.exit(f"La descarga llegó incompleta: {tamano} de {esperado} bytes.")
    if tamano < 50 * 1024 * 1024:
        sys.exit(f"El ISO de virtio-win pesa muy poco ({tamano} bytes): algo cambió en el servidor.")

    datos = {"url": url, "sha256": calculo.hexdigest(), "tamano": tamano, "version": version}
    with open(destino, "w", encoding="utf-8") as salida:
        json.dump(datos, salida)
    print(json.dumps(datos, indent=2))


if __name__ == "__main__":
    main()

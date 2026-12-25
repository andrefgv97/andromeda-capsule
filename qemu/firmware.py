#!/usr/bin/env python3
"""Baja el firmware UEFI (OVMF) de Debian y lo deja en una carpeta.

    python3 qemu/firmware.py <carpeta de destino> <linux | windows11>...

- linux: el de Debian estable, para las cápsulas Linux.
- windows11: el de Debian 12. El instalador de Windows 11 exige un firmware que admita Arranque seguro (Secure Boot), y
  el de Debian solo lo admite sin pedir SMM hasta la 2023.11-6; los hipervisores de Windows y de Apple no tienen SMM.

De cada uno deja ovmf-<cual>-codigo.fd, ovmf-<cual>-variables.fd y ovmf-<cual>-licencia.txt, y en firmware.txt de dónde
salieron. Se toman del índice de Debian, se comprueban con su sha256 y se sacan del .deb aquí mismo (ar + tar.xz), sin
depender de las herramientas de cada sistema.
"""
import hashlib
import io
import lzma
import os
import sys
import tarfile
import time
import urllib.request

BASE = "https://deb.debian.org/debian/"
DEBIAN = {"linux": "trixie", "windows11": "bookworm"}
CAPSULAS = {"linux": "Linux", "windows11": "Windows 11"}
# Las dos memorias flash juntas tienen que medir 4 MiB, como las espera QEMU con este firmware.
ARCHIVOS = (
    ("usr/share/OVMF/OVMF_CODE_4M.fd", "codigo.fd", 3653632),
    ("usr/share/OVMF/OVMF_VARS_4M.fd", "variables.fd", 540672),
    ("usr/share/doc/ovmf/copyright", "licencia.txt", None),
)


def bajar(url):
    for intento in range(4):
        try:
            return urllib.request.urlopen(url, timeout=120).read()
        except OSError as error:
            if intento == 3:
                sys.exit(f"No pude bajar {url}: {error}")
            time.sleep(5 * (intento + 1))


def paquete_ovmf(debian):
    indice = lzma.decompress(bajar(f"{BASE}dists/{debian}/main/binary-all/Packages.xz")).decode()
    for bloque in indice.split("\n\n"):
        campos = {}
        for linea in bloque.splitlines():
            if ":" in linea and not linea.startswith(" "):
                clave, valor = linea.split(":", 1)
                campos[clave.strip()] = valor.strip()
        if campos.get("Package") == "ovmf":
            datos = bajar(BASE + campos["Filename"])
            if hashlib.sha256(datos).hexdigest() != campos["SHA256"]:
                sys.exit("El paquete ovmf no coincide con el sha256 del índice de Debian.")
            return campos, datos
    sys.exit("No encontré el paquete ovmf en el índice de Debian.")


def contenido(datos):
    """El data.tar de un .deb (un archivo «ar»)."""
    if datos[:8] != b"!<arch>\n":
        sys.exit("El paquete ovmf no tiene forma de .deb.")
    pos = 8
    while pos + 60 <= len(datos):
        cabecera = datos[pos:pos + 60]
        nombre = cabecera[:16].decode("ascii", "replace").strip().rstrip("/")
        tamano = int(cabecera[48:58].decode("ascii").strip())
        if nombre.startswith("data.tar"):
            return tarfile.open(fileobj=io.BytesIO(datos[pos + 60:pos + 60 + tamano]), mode="r:*")
        pos += 60 + tamano + (tamano & 1)
    sys.exit("El .deb de ovmf no trae data.tar.")


def main():
    destino, cuales = sys.argv[1], sys.argv[2:]
    os.makedirs(destino, exist_ok=True)
    origen = ""
    for cual in cuales:
        campos, datos = paquete_ovmf(DEBIAN[cual])
        tar = contenido(datos)
        for ruta, nombre, tamano in ARCHIVOS:
            miembro = tar.extractfile(tar.getmember("./" + ruta))
            bytes_ = miembro.read() if miembro else b""
            if not bytes_ or (tamano and len(bytes_) != tamano):
                sys.exit(f"{ruta} mide {len(bytes_)} bytes y no es lo que se esperaba.")
            with open(os.path.join(destino, f"ovmf-{cual}-{nombre}"), "wb") as salida:
                salida.write(bytes_)
        origen += f'  {campos["Version"]} (cápsulas de {CAPSULAS[cual]})\n  {BASE}{campos["Filename"]}\n  sha256 {campos["SHA256"]}\n'
        print(f'OVMF de Debian para {CAPSULAS[cual]}: {campos["Version"]}')
    with open(os.path.join(destino, "firmware.txt"), "w", encoding="utf-8", newline="\n") as salida:
        salida.write(origen)


main()

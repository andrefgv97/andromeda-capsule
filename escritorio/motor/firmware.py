#!/usr/bin/env python3
"""Baja el firmware UEFI (OVMF) de Debian estable y lo deja en una carpeta.

Uso: python3 firmware.py <carpeta de destino> [versión de Debian]

Es el mismo OVMF que usa la app de Mac: OVMF_CODE_4M.fd admite Arranque seguro sin pedir SMM, que el hipervisor de
Windows no ofrece. Se toma del índice de Debian, se comprueba con su sha256 y se saca del .deb aquí mismo (ar + tar.xz),
sin depender de las herramientas de cada sistema. Deja también firmware.json, para FUENTES.txt.
"""
import hashlib
import io
import json
import lzma
import os
import sys
import tarfile
import time
import urllib.request

BASE = "https://deb.debian.org/debian/"
ARCHIVOS = {
    "usr/share/OVMF/OVMF_CODE_4M.fd": "ovmf-codigo.fd",
    "usr/share/OVMF/OVMF_VARS_4M.fd": "ovmf-variables.fd",
    "usr/share/doc/ovmf/copyright": "ovmf-licencia.txt",
}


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
    destino = sys.argv[1]
    debian = sys.argv[2] if len(sys.argv) > 2 else "trixie"
    os.makedirs(destino, exist_ok=True)
    campos, datos = paquete_ovmf(debian)
    tar = contenido(datos)
    for origen, nombre in ARCHIVOS.items():
        miembro = tar.extractfile(tar.getmember("./" + origen))
        if miembro is None:
            sys.exit(f"Al paquete ovmf le falta {origen}")
        with open(os.path.join(destino, nombre), "wb") as salida:
            salida.write(miembro.read())
    # Las dos memorias flash juntas tienen que medir 4 MiB, como las espera QEMU con este firmware.
    codigo = os.path.getsize(os.path.join(destino, "ovmf-codigo.fd"))
    variables = os.path.getsize(os.path.join(destino, "ovmf-variables.fd"))
    if codigo + variables != 4 * 1024 * 1024:
        sys.exit(f"El firmware mide {codigo} + {variables} bytes y se esperaban 4 MiB.")
    with open(os.path.join(destino, "firmware.json"), "w", encoding="utf-8") as salida:
        json.dump({"version": campos["Version"], "url": BASE + campos["Filename"], "sha256": campos["SHA256"]}, salida)
    print("OVMF de Debian:", campos["Version"])


main()

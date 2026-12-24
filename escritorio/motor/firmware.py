#!/usr/bin/env python3
"""Baja el firmware UEFI (OVMF) de Debian y lo deja en una carpeta.

Uso: python3 firmware.py <carpeta de destino> [--windows11]

Las cápsulas Linux usan el de Debian estable. Con --windows11 baja además el de Debian 12, para las cápsulas de
Windows 11: su instalador exige un firmware que admita Arranque seguro, y desde la 2023.11-7 el OVMF de Debian
solo lo admite pidiendo SMM, que esta app no usa. Se toman del índice de Debian, se comprueban con su sha256 y se sacan
del .deb aquí mismo (ar + tar.xz), sin depender de las herramientas de cada sistema. Deja también firmware.txt, para
FUENTES.txt.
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
CODIGO, VARIABLES = "usr/share/OVMF/OVMF_CODE_4M.fd", "usr/share/OVMF/OVMF_VARS_4M.fd"
# Las dos memorias flash juntas tienen que medir 4 MiB, como las espera QEMU con este firmware.
TAMANO_CODIGO, TAMANO_VARIABLES = 3653632, 540672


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


def guardar(debian, destino, archivos):
    """Copia a <destino> los archivos pedidos del paquete de esa versión de Debian, y devuelve de dónde salieron."""
    campos, datos = paquete_ovmf(debian)
    tar = contenido(datos)
    for origen, (archivo, tamano) in archivos.items():
        miembro = tar.extractfile(tar.getmember("./" + origen))
        bytes_ = miembro.read() if miembro else b""
        if not bytes_ or (tamano and len(bytes_) != tamano):
            sys.exit(f"{origen} mide {len(bytes_)} bytes y no es lo que se esperaba.")
        with open(os.path.join(destino, archivo), "wb") as salida:
            salida.write(bytes_)
    print("OVMF de Debian:", campos["Version"])
    return f'  {campos["Version"]} {BASE}{campos["Filename"]}\n  sha256 {campos["SHA256"]}\n'


def main():
    destino = sys.argv[1]
    os.makedirs(destino, exist_ok=True)
    origen = guardar("trixie", destino, {
        CODIGO: ("ovmf-codigo.fd", TAMANO_CODIGO),
        VARIABLES: ("ovmf-variables.fd", TAMANO_VARIABLES),
        "usr/share/doc/ovmf/copyright": ("ovmf-licencia.txt", None),
    })
    if "--windows11" in sys.argv:
        origen += "  El de las cápsulas de Windows 11, con Arranque seguro:\n"
        origen += guardar("bookworm", destino, {CODIGO: ("ovmf-codigo-windows11.fd", TAMANO_CODIGO)})
    with open(os.path.join(destino, "firmware.txt"), "w", encoding="utf-8", newline="\n") as salida:
        salida.write(origen)


main()

#!/usr/bin/env python3
"""Comprueba que un firmware UEFI admite Arranque seguro (Secure Boot): lo enciende en el emulador y busca en su
consola la variable SecureBoot. Sin ella, el instalador de Windows 11 dice que la PC no cumple y no deja seguir.

    python3 qemu/probar-arranque-seguro.py <qemu-system-x86_64> <su carpeta de datos> <código.fd> <variables.fd>
"""
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time

qemu, datos, codigo, plantilla = sys.argv[1:]
with tempfile.TemporaryDirectory() as carpeta:
    variables = shutil.copy(plantilla, f"{carpeta}/variables.fd")
    equipo = subprocess.Popen(
        [qemu, "-L", datos, "-nodefaults", "-machine", "q35,smm=off", "-accel", "tcg", "-cpu", "max", "-m", "512",
         "-display", "none", "-serial", "stdio",
         "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={codigo}",
         "-drive", f"if=pflash,format=raw,unit=1,file={variables}"],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    salida = bytearray()

    def leer():
        while byte := equipo.stdout.read(1):
            salida.extend(byte)

    threading.Thread(target=leer, daemon=True).start()

    def hasta(texto, segundos):
        limite = time.time() + segundos
        while texto not in salida and time.time() < limite:
            time.sleep(0.2)
        return texto in salida

    try:
        if not hasta(b"Shell>", 180):
            sys.exit("El firmware no llegó a su consola.")
        time.sleep(1)
        for letra in "setvar SecureBoot -guid 8be4df61-93ca-11d2-aa0d-00e098032b8c\r":
            equipo.stdin.write(letra.encode())
            equipo.stdin.flush()
            time.sleep(0.03)
        if not hasta(b"0001 Bytes", 30):
            texto = re.sub(rb"\x1b\[[0-9;?=]*[A-Za-z]", b"", bytes(salida)).decode("latin1")
            sys.exit("El firmware no admite Arranque seguro:\n" + texto[-300:])
        print("El firmware admite Arranque seguro.")
    finally:
        equipo.kill()

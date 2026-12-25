#!/usr/bin/env python3
"""Revisa el parche interrupciones-que-se-mudan: le habla al controlador de interrupciones (IOAPIC) de QEMU como lo hace
un sistema y mira a qué procesador y con qué número sale cada aviso.

  python3 escritorio/motor/probar-interrupciones.py <carpeta del motor de Linux>
"""
import os
import re
import socket
import subprocess
import sys
import tempfile
import time

motor = os.path.abspath(sys.argv[1])
trabajo = tempfile.mkdtemp()
enchufe, registro = os.path.join(trabajo, "qtest"), os.path.join(trabajo, "avisos.log")
qemu = subprocess.Popen(
    [f"{motor}/bin/qemu-system-x86_64", "-L", f"{motor}/share/qemu", "-machine", "pc-q35-11.2,smm=off", "-accel", "qtest", "-smp", "4",
     "-m", "64M", "-nodefaults", "-display", "none", "-qtest", f"unix:{enchufe},server=on,wait=off", "-qtest-log", "none", "-trace", "apic_deliver_irq", "-D", registro],
    env={**os.environ, "QEMU_MODULE_DIR": f"{motor}/lib/qemu"})
conexion = socket.socket(socket.AF_UNIX)
for _ in range(200):
    try:
        conexion.connect(enchufe)
        break
    except OSError:
        time.sleep(0.05)
canal = conexion.makefile("rw")

IOAPIC = 0xFEC00000
NIVEL, PAUSADA, PENDIENTE = 0x8000, 0x10000, 0x4000
vistos = 0


def orden(texto):
    canal.write(texto + "\n")
    canal.flush()
    respuesta = canal.readline().split()
    assert respuesta[0] == "OK", (texto, respuesta)
    return respuesta[1:]


def procesador(pin, cual):
    """La mitad de arriba de la ruta de un pin."""
    orden(f"writel {IOAPIC:#x} {0x11 + 2 * pin:#x}")
    orden(f"writel {IOAPIC + 0x10:#x} {cual << 24:#x}")


def numero(pin, valor):
    """La mitad de abajo: el número con que sale y sus marcas."""
    orden(f"writel {IOAPIC:#x} {0x10 + 2 * pin:#x}")
    orden(f"writel {IOAPIC + 0x10:#x} {valor:#x}")


def pendiente(pin):
    orden(f"writel {IOAPIC:#x} {0x10 + 2 * pin:#x}")
    return bool(int(orden(f"readl {IOAPIC + 0x10:#x}")[0], 16) & PENDIENTE)


def cable(pin, nivel):
    orden(f"set_irq_in /machine/q35/ioapic unnamed-gpio-in {pin} {nivel}")


def atendida(valor):
    orden(f"writel {IOAPIC + 0x40:#x} {valor:#x}")


def salieron():
    """Los avisos nuevos, como (procesador, número)."""
    global vistos
    todos = re.findall(r"apic_deliver_irq dest (\d+) .*?vector (\d+)", open(registro).read())
    nuevos, vistos = todos[vistos:], len(todos)
    return [(int(a), int(b)) for a, b in nuevos]


def tecla():
    cable(1, 1)
    cable(1, 0)
    return salieron()


def revisar(que, salio, esperado):
    print(f"{'BIEN ' if salio == esperado else 'FALLA'} {que}: {salio}")
    if salio != esperado:
        sys.exit(f"se esperaba {esperado}")


try:
    procesador(1, 0)
    numero(1, 0x31)
    salieron()
    revisar("teclado, antes de mudarse", tecla(), [(0, 0x31)])
    procesador(1, 2)
    revisar("entre las dos mitades sale por la ruta vieja", tecla(), [(0, 0x31)])
    numero(1, 0x42)
    revisar("ya mudado", tecla(), [(2, 0x42)])
    numero(1, 0x42 | PAUSADA)
    procesador(1, 1)
    numero(1, 0x43)
    revisar("mudado con pausa", tecla(), [(1, 0x43)])
    procesador(1, 3)
    time.sleep(1.2)
    revisar("si la segunda mitad nunca llega, la ruta nueva entra sola", tecla(), [(3, 0x43)])

    procesador(9, 0)
    numero(9, 0x51 | NIVEL)
    cable(9, 1)
    revisar("botón de encendido", salieron(), [(0, 0x51)])
    cable(9, 0)
    procesador(9, 1)
    numero(9, 0x62 | NIVEL)
    atendida(0x51)
    revisar("mudado mientras lo atendían, no queda pendiente", pendiente(9), False)
    cable(9, 1)
    revisar("y vuelve a sonar", salieron(), [(1, 0x62)])
finally:
    qemu.kill()

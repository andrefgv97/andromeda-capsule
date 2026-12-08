#!/usr/bin/env python3
"""Prueba Suspender con el paquete QEMU, como lo hace la app con una cápsula de Windows que se suspende.

Arranca el equipo de esa cápsula (disco SATA, dos CD, red e1000e, USB con tableta, video virtio-vga, sonido HDA,
TPM 2.0 con swtpm y el canal del portapapeles), con el emulador (TCG: los Mac de GitHub no tienen hipervisor).
Guarda su memoria en un archivo por QMP (stop + migrate a un archivo), cierra QEMU, arranca otro con
-incoming defer, le da el archivo (migrate-incoming), le pide seguir (cont: se guardó detenido) y revisa que el
equipo siga corriendo.

    python3 qemu/probar-suspender.py <carpeta QEMU del paquete>

Sale con 0 si todo salió bien. Si QEMU no puede guardar o cargar el estado de algún dispositivo, lo dice.
"""
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time

# El mismo tipo de máquina que fija la app (MotorQEMU.maquina). MAQUINA_PRUEBA lo cambia para probar con otro QEMU.
MAQUINA = os.environ.get("MAQUINA_PRUEBA", "pc-q35-10.2")


class QMP:
    """Un cliente mínimo de QMP por un socket Unix."""

    def __init__(self, ruta, espera=60):
        fin = time.time() + espera
        while True:
            try:
                self.conexion = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                self.conexion.connect(ruta)
                break
            except OSError:
                self.conexion.close()
                if time.time() > fin:
                    raise RuntimeError(f"QMP no abrió {ruta}")
                time.sleep(0.2)
        self.conexion.settimeout(600)
        self.archivo = self.conexion.makefile("rw", encoding="utf-8", newline="\n")
        saludo = json.loads(self.archivo.readline())
        version = saludo.get("QMP", {}).get("version", {}).get("qemu", {})
        print(f"  QMP: QEMU {version.get('major')}.{version.get('minor')}.{version.get('micro')}")
        self.comando("qmp_capabilities")

    def comando(self, nombre, argumentos=None):
        mensaje = {"execute": nombre}
        if argumentos is not None:
            mensaje["arguments"] = argumentos
        self.archivo.write(json.dumps(mensaje) + "\n")
        self.archivo.flush()
        while True:
            linea = self.archivo.readline()
            if not linea:
                raise RuntimeError(f"QEMU cerró QMP durante {nombre}")
            respuesta = json.loads(linea)
            if "return" in respuesta:
                return respuesta["return"]
            if "error" in respuesta:
                raise RuntimeError(f"{nombre}: {respuesta['error'].get('desc')}")
            if "event" in respuesta:
                print(f"  evento: {respuesta['event']}")

    def cerrar(self):
        try:
            self.archivo.close()
            self.conexion.close()
        except OSError:
            pass


def esperar_archivo(ruta, segundos):
    fin = time.time() + segundos
    while not os.path.exists(ruta):
        if time.time() > fin:
            raise RuntimeError(f"No apareció {ruta}")
        time.sleep(0.1)


def esperar_migracion(qmp, segundos, lado):
    fin = time.time() + segundos
    while time.time() < fin:
        info = qmp.comando("query-migrate")
        estado = info.get("status", "")
        if estado == "completed":
            return info
        if estado in ("failed", "cancelled"):
            raise RuntimeError(f"{lado}: {estado}: {info.get('error-desc', '')}")
        time.sleep(0.25)
    raise RuntimeError(f"{lado}: tardó más de {segundos} s")


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    paquete = os.path.abspath(sys.argv[1])
    qemu = os.path.join(paquete, "Windows.app/Contents/MacOS/qemu-system-x86_64")
    swtpm = os.path.join(paquete, "bin/swtpm")
    qemu_img = os.path.join(paquete, "bin/qemu-img")
    for programa in (qemu, swtpm, qemu_img):
        if not os.access(programa, os.X_OK):
            print(f"Falta {programa}")
            return 1

    # Rutas cortas: macOS no acepta rutas de socket de más de 104 caracteres.
    trabajo = tempfile.mkdtemp(prefix="aqs.", dir="/tmp")
    disco = os.path.join(trabajo, "disco.img")
    variables = os.path.join(trabajo, "efi-vars.fd")
    carpeta_tpm = os.path.join(trabajo, "tpm")
    estado = os.path.join(trabajo, "estado-qemu.bin")
    os.makedirs(carpeta_tpm)
    subprocess.run([qemu_img, "create", "-f", "raw", disco, "256M"], check=True, stdout=subprocess.DEVNULL)
    shutil.copyfile(os.path.join(paquete, "share/ovmf/OVMF_VARS_4M.fd"), variables)
    # Dos «CD» de relleno, como la ISO de Windows y el de controladores.
    cds = []
    for nombre in ("windows.iso", "virtio-win.iso"):
        ruta = os.path.join(trabajo, nombre)
        with open(ruta, "wb") as cd:
            cd.truncate(4 * 1024 * 1024)
        cds.append(ruta)

    procesos = []

    def arrancar_tpm(sufijo):
        socket_tpm = os.path.join(trabajo, f"tpm{sufijo}.sock")
        registro = open(os.path.join(trabajo, f"swtpm{sufijo}.log"), "w")
        tpm = subprocess.Popen([swtpm, "socket", "--tpm2", "--tpmstate", f"dir={carpeta_tpm}",
                                "--ctrl", f"type=unixio,path={socket_tpm}", "--terminate"],
                               stdout=registro, stderr=subprocess.STDOUT)
        procesos.append(tpm)
        esperar_archivo(socket_tpm, 10)
        return tpm, socket_tpm

    def arrancar_qemu(sufijo, socket_tpm, continuar):
        socket_qmp = os.path.join(trabajo, f"qmp{sufijo}.sock")
        argumentos = [
            qemu, "-L", os.path.join(paquete, "share/qemu"),
            "-machine", f"{MAQUINA},smm=off,hpet=off",
            "-accel", "tcg", "-smp", "2", "-m", "512M",
            "-rtc", "base=localtime",
            "-drive", "if=pflash,format=raw,unit=0,readonly=on,file="
            + os.path.join(paquete, "share/ovmf/OVMF_CODE_4M.fd"),
            "-drive", f"if=pflash,format=raw,unit=1,file={variables}",
            "-drive", f"if=none,id=disco,format=raw,discard=unmap,detect-zeroes=unmap,file={disco}",
            "-device", "ide-hd,drive=disco,bus=ide.2,serial=andromeda,rotation_rate=1,bootindex=1",
            "-netdev", "user,id=red",
            "-device", "e1000e,netdev=red,mac=52:54:00:12:34:56,romfile=",
            "-device", "qemu-xhci,id=xhci",
            "-device", "usb-tablet,bus=xhci.0",
            "-device", "virtio-vga,xres=1920,yres=1080",
            "-chardev", f"socket,id=chrtpm,path={socket_tpm}",
            "-tpmdev", "emulator,id=tpm0,chardev=chrtpm",
            "-device", "tpm-tis,tpmdev=tpm0",
            "-global", "ICH9-LPC.disable_s3=1",
            "-global", "ICH9-LPC.disable_s4=1",
            "-qmp", f"unix:{socket_qmp},server=on,wait=off",
            "-display", "none",
            "-drive", f"if=none,id=dvd,format=raw,media=cdrom,readonly=on,file={cds[0]}",
            "-device", "ide-cd,drive=dvd,bus=ide.0,bootindex=0",
            "-drive", f"if=none,id=controladores,format=raw,media=cdrom,readonly=on,file={cds[1]}",
            "-device", "ide-cd,drive=controladores,bus=ide.1",
            # Sin bocinas en la Mac de prueba: el mismo dispositivo de sonido, con un audio que no suena.
            "-audiodev", "none,id=sonido",
            "-device", "ich9-intel-hda",
            "-device", "hda-output,audiodev=sonido",
        ]
        # qemu-vdagent guarda su estado desde QEMU 9.1: con uno más viejo (para probar este guion) se quita.
        if not os.environ.get("PRUEBA_SIN_PORTAPAPELES"):
            argumentos += [
                "-device", "virtio-serial-pci,id=serie",
                "-chardev", "qemu-vdagent,id=vdagent,name=vdagent,clipboard=on,mouse=off",
                "-device", "virtserialport,bus=serie.0,chardev=vdagent,name=com.redhat.spice.0",
            ]
        if continuar:
            argumentos += ["-incoming", "defer"]
        registro = open(os.path.join(trabajo, f"qemu{sufijo}.log"), "w")
        proceso = subprocess.Popen(argumentos, stdout=registro, stderr=subprocess.STDOUT)
        procesos.append(proceso)
        return proceso, socket_qmp

    def canal():
        return [{"channel-type": "main", "addr": {"transport": "file", "filename": estado, "offset": 0}}]

    bien = False
    try:
        print("1. Arranca el equipo de una cápsula de Windows que se suspende (TCG)")
        tpm, socket_tpm = arrancar_tpm("-a")
        qemu_a, socket_qmp = arrancar_qemu("-a", socket_tpm, continuar=False)
        qmp = QMP(socket_qmp)
        # Unos segundos para que el firmware arranque y prepare el TPM.
        time.sleep(20)
        if qemu_a.poll() is not None:
            raise RuntimeError("QEMU se cerró antes de suspender")

        print("2. Suspender: stop y migrate a un archivo")
        qmp.comando("stop")
        qmp.comando("migrate", {"channels": canal()})
        info = esperar_migracion(qmp, 300, "guardar")
        print(f"  guardado: {os.path.getsize(estado) / 1048576:.1f} MB en {info.get('total-time', '?')} ms")
        qmp.comando("quit")
        qmp.cerrar()
        qemu_a.wait(timeout=60)
        tpm.wait(timeout=30)

        print("3. Continuar: otro QEMU con -incoming defer y migrate-incoming")
        tpm, socket_tpm = arrancar_tpm("-b")
        qemu_b, socket_qmp = arrancar_qemu("-b", socket_tpm, continuar=True)
        qmp = QMP(socket_qmp)
        qmp.comando("migrate-incoming", {"channels": canal()})
        esperar_migracion(qmp, 600, "cargar")
        estado_vm = qmp.comando("query-status")
        print(f"  estado al cargar: {estado_vm}")
        # Se guardó con el equipo detenido: QEMU lo carga en pausa y hay que pedirle que siga (la app hace lo mismo).
        if not estado_vm.get("running"):
            qmp.comando("cont")
        time.sleep(5)
        estado_vm = qmp.comando("query-status")
        if not estado_vm.get("running") or qemu_b.poll() is not None:
            raise RuntimeError(f"el equipo no siguió corriendo: {estado_vm}")
        print(f"  sigue corriendo: {estado_vm}")
        qmp.comando("quit")
        qmp.cerrar()
        qemu_b.wait(timeout=60)
        bien = True
        print("Suspender y continuar: bien.")
    except Exception as falla:  # noqa: BLE001 — cualquier falla se informa con los registros
        print(f"Suspender y continuar: FALLÓ: {falla}")
    finally:
        for proceso in procesos:
            if proceso.poll() is None:
                proceso.kill()
        for nombre in sorted(os.listdir(trabajo)):
            if nombre.endswith(".log"):
                with open(os.path.join(trabajo, nombre), errors="replace") as registro:
                    contenido = registro.read().strip()
                if contenido:
                    print(f"--- {nombre}")
                    print(contenido[-4000:])
        shutil.rmtree(trabajo, ignore_errors=True)
    return 0 if bien else 1


if __name__ == "__main__":
    sys.exit(main())

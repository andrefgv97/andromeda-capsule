"""Temporal: ¿se pierden despertadores con el hipervisor de Windows? Un Linux mínimo que solo duerme ratos cortos."""
import glob, gzip, os, re, shutil, struct, subprocess, sys, time
motor, iso, minutos, variantes = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]), float(sys.argv[3]), sys.argv[4:]
sys.stdout.reconfigure(encoding="utf8", errors="replace")
d = os.path.join(os.environ["RUNNER_TEMP"], "r"); os.makedirs(d, exist_ok=True); aqui = os.path.dirname(os.path.abspath(__file__))
print(subprocess.run(["powershell", "-Command", "(Get-CimInstance Win32_Processor).Name"], capture_output=True, text=True).stdout.strip(), flush=True)
subprocess.run([sys.executable, "-m", "ziglang", "cc", "-target", "x86_64-linux-musl", "-static", "-O2", "-o", d + "/init", aqui + "/relojes.c"], check=True)
subprocess.run(["7z", "e", "-y", f"-o{d}", iso, "images/pxeboot/vmlinuz"], check=True, stdout=subprocess.DEVNULL)
def entrada(nombre, modo, datos=b"", rdev=(0, 0)):
    n = nombre.encode() + b"\0"; c = b"070701" + b"".join(b"%08X" % x for x in (1, modo, 0, 0, 1, 0, len(datos), 0, 0, rdev[0], rdev[1], len(n), 0)) + n
    c += b"\0" * (-len(c) % 4) + datos; return c + b"\0" * (-len(c) % 4)
with gzip.open(d + "/i.gz", "wb") as f: f.write(entrada("dev", 0o40755) + entrada("dev/console", 0o20600, rdev=(5, 1)) + entrada("init", 0o100755, open(d + "/init", "rb").read()) + entrada("TRAILER!!!", 0))
for v in variantes:
    acel, cpu, linea, maquina = "whpx", "host", "", "q35,smm=off,hpet=off,vmport=off"
    for x in v.split("+"):
        if x == "sinhyperv": acel += ",hyperv=off"
        if x == "sinirqchip": acel += ",kernel-irqchip=off"
        if x.startswith("cpu="): cpu = x[4:]
        if x.startswith("linea="): linea += " " + x[6:]
        if x == "conhpet": maquina = "q35,smm=off,vmport=off"
    for carga in (0, 4):
        serie = d + "/serie.log"
        if os.path.exists(serie): os.remove(serie)
        ocupados = [subprocess.Popen([sys.executable, "-c", "while True: sum(range(10**6))"]) for _ in range(carga)]
        q = subprocess.Popen([motor + "/qemu-system-x86_64.exe", "-L", motor + "/datos", "-nodefaults", "-no-user-config", "-machine", maquina, "-accel", acel, "-cpu", cpu, "-smp", "cpus=4,sockets=1,cores=4,threads=1",
          "-m", "1024M", "-display", "none", "-serial", "file:" + serie, "-kernel", d + "/vmlinuz", "-initrd", d + "/i.gz", "-append", "console=ttyS0 quiet" + linea], stderr=open(d + "/error.log", "w"))
        time.sleep(minutos * 60); vivo = q.poll() is None; q.kill(); [o.kill() for o in ocupados]; q.wait()
        x = open(serie, "rb").read().decode("utf8", "replace").replace("\r", "") if os.path.exists(serie) else ""
        i = x.find("LISTO"); x = x[i:] if i >= 0 else x[-600:]; lineas = x.split("\n")
        print(f"\n######## {v}, carga {carga}: {sum('PARADO' in l for l in lineas)} avisos de parado, {sum('TARDE' in l for l in lineas)} despertares tarde{'' if vivo else ' · QEMU SE CERRÓ'}\n" + " · ".join(lineas[:4]) + "\n" + "\n".join([l for l in lineas[4:] if "PARADO" in l or "TARDE" in l][:14] + [l for l in lineas if l.startswith("minuto")][-1:]), flush=True)

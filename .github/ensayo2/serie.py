"""Temporal: ¿se traba el puerto serie? Un Linux mínimo escribe sin parar y avisa por otro puerto si se queda quieto."""
import json, os, random, re, shutil, socket, subprocess, sys, time
motor, nucleo, inicial, minutos, variantes = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]), os.path.abspath(sys.argv[3]), float(sys.argv[4]), sys.argv[5:]
win = os.name == "nt"; sys.stdout.reconfigure(encoding="utf8", errors="replace")
d = os.path.join(os.environ.get("RUNNER_TEMP", "/tmp"), "t"); os.makedirs(d, exist_ok=True); env = {**os.environ, "QEMU_MODULE_DIR": motor + "/lib/qemu"}
programa, datos, acel0 = (motor + "/qemu-system-x86_64.exe", motor + "/datos", "whpx") if win else (motor + "/bin/qemu-system-x86_64", motor + "/share/qemu", "kvm" if os.access("/dev/kvm", os.W_OK) else "tcg,thread=multi")
if inicial.endswith(".c"):
    import gzip
    subprocess.run([sys.executable, "-m", "ziglang", "cc", "-target", "x86_64-linux-musl", "-static", "-O2", "-o", d + "/init", inicial], check=True)
    def entrada(nombre, modo, datos=b"", rdev=(0, 0)):
        n = nombre.encode() + b"\0"; c = b"070701" + b"".join(b"%08X" % x for x in (1, modo, 0, 0, 1, 0, len(datos), 0, 0, rdev[0], rdev[1], len(n), 0)) + n
        c += b"\0" * (-len(c) % 4) + datos; return c + b"\0" * (-len(c) % 4)
    inicial = d + "/i.gz"
    with gzip.open(inicial, "wb") as g: g.write(entrada("dev", 0o40755) + entrada("dev/console", 0o20600, rdev=(5, 1)) + entrada("init", 0o100755, open(d + "/init", "rb").read()) + entrada("TRAILER!!!", 0))
def vida(v, limite):
    shutil.copy(motor + "/firmware/ovmf-linux-variables.fd", d + "/vars.fd"); dicho = d + "/dicho.log"; open(dicho, "w").close()
    q = subprocess.Popen([programa, "-L", datos, "-nodefaults", "-no-user-config", "-machine", "pc-q35-11.2,smm=off,hpet=off,vmport=off", "-accel", acel0, "-cpu", "max" if "tcg" in acel0 else "host", "-smp", "cpus=4,sockets=1,cores=4,threads=1", "-m", "1024M", "-display", "none",
      "-qmp", "tcp:127.0.0.1:4457,server=on,wait=off", "-serial", "file:" + d + "/serie.log", "-chardev", "file,id=dicho,path=" + dicho, "-device", "isa-debugcon,iobase=0x402,chardev=dicho",
      "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={motor}/firmware/ovmf-linux-codigo.fd", "-drive", f"if=pflash,format=raw,unit=1,file={d}/vars.fd",
      "-kernel", nucleo, "-initrd", inicial, "-append", "console=tty0 " + v, "-device", "virtio-vga"], env=env, stderr=open(d + "/error.log", "w"))
    for _ in range(100):
        try: s = socket.create_connection(("127.0.0.1", 4457)); break
        except OSError: time.sleep(0.1)
    f = s.makefile("rw"); f.readline()
    def qmp(que, **a):
        f.write(json.dumps({"execute": que, "arguments": a}) + "\n"); f.flush()
        while "event" in (r := json.loads(f.readline())): pass
        return r.get("return", r)
    qmp("qmp_capabilities"); leer = lambda: open(dicho, "rb").read().decode("utf8", "replace")
    while time.time() < limite and "ATORADO" not in leer() and q.poll() is None: time.sleep(0.3)
    if "ATORADO" in leer():
        for que in ("x-query-interrupt-controllers", "x-query-irq"): r = qmp(que); print("\n".join(l for l in (r.get("human-readable-text") or str(r)).split("\n") if "masked fixed" not in l)[:1500])
        time.sleep(13); print(leer()[-1500:], flush=True)
    x = leer(); m = re.findall(r"(\d+) vueltas, (\d+) letras", x); e = open(d + "/error.log").read(); q.kill(); q.wait()
    return int(m[-1][0]) if m else 0, x.count("ATORADO"), x.count("SIGUE"), e[-300:]
for v in variantes:
    fin, vidas, total, atorados, siguen = time.time() + minutos * 60, 0, 0, 0, 0
    while time.time() < fin:
        a, b, c, e = vida(v, fin); vidas += 1; total += a; atorados += b; siguen += c
    print(f"\n######## {'Windows' if win else acel0} · {v}: {vidas} encendidos, {total} vueltas, {atorados} atorones ({siguen} siguieron solos) · {e}\n", flush=True)

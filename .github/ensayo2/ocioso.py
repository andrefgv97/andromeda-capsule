"""Temporal: ¿se pierde un despertador cuando la cápsula está quieta? Un Linux mínimo duerme ratos cortos y cada despertar se ve desde afuera."""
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
    shutil.copy(motor + "/firmware/ovmf-linux-variables.fd", d + "/vars.fd"); dicho = d + "/dicho.log"; open(dicho, "w").close(); acel, cpu, linea, n = acel0, "max" if "tcg" in acel0 else "host", "", 4
    if win: cpu += ",-amx-tile,-amx-int8,-amx-bf16,-amx-fp16,-amx-complex,-xfd"
    for x in v.split("+"):
        if x == "sinhyperv": acel += ",hyperv=off"
        elif x == "sinirqchip": acel += ",kernel-irqchip=off"
        elif x == "uno": n = 1
        elif x.startswith("linea="): linea += " " + x[6:]
        elif x.startswith("cpu="): cpu += "," + x[4:]
        else: linea += " " + x
    q = subprocess.Popen([programa, "-L", datos, "-nodefaults", "-no-user-config", "-machine", "pc-q35-11.2,smm=off,hpet=off,vmport=off", "-accel", acel, "-cpu", cpu, "-smp", f"cpus={n},sockets=1,cores={n},threads=1", "-m", "1024M", "-display", "none",
      "-qmp", "tcp:127.0.0.1:4457,server=on,wait=off", "-serial", "file:" + d + "/serie.log", "-chardev", "file,id=dicho,path=" + dicho, "-device", "isa-debugcon,iobase=0x402,chardev=dicho",
      "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={motor}/firmware/ovmf-linux-codigo.fd", "-drive", f"if=pflash,format=raw,unit=1,file={d}/vars.fd",
      "-kernel", nucleo, "-initrd", inicial, "-append", "console=ttyS0 quiet" + linea, "-device", "virtio-vga"], env=env, stderr=open(d + "/error.log", "w"))
    for _ in range(100):
        try: s = socket.create_connection(("127.0.0.1", 4457)); break
        except OSError: time.sleep(0.1)
    f = s.makefile("rw"); f.readline()
    def qmp(que, **a):
        f.write(json.dumps({"execute": que, "arguments": a}) + "\n"); f.flush()
        while "event" in (r := json.loads(f.readline())): pass
        return r.get("return", r)
    qmp("qmp_capabilities"); largo = lambda: os.path.getsize(dicho); leer = lambda: open(dicho, "rb").read().decode("utf8", "replace")
    t = time.time()
    while "LISTO" not in leer() and time.time() - t < 90 and q.poll() is None: time.sleep(0.2)
    if "LISTO" not in leer(): print(v, "no arrancó", open(d + "/serie.log", errors="replace").read()[-500:], open(d + "/error.log").read()[-300:], flush=True); q.kill(); q.wait(); return 0, 0
    atorones, antes, cambio = 0, 0, time.time()
    while time.time() < limite and q.poll() is None:
        x = largo()
        if x != antes: antes, cambio = x, time.time()
        if time.time() - cambio > 4:
            atorones += 1; print(f"  {v}: ATORADA; lo último que dijo: {leer().split(chr(10))[-2]!r}", flush=True); rescate = None
            for nombre, hacer in (("esperar 8 s más", lambda: time.sleep(8)), ("una tecla", lambda: [qmp("input-send-event", events=[{"type": "key", "data": {"down": b, "key": {"type": "qcode", "data": "a"}}}]) for b in (True, False)]),
              ("el botón de encendido", lambda: qmp("system_powerdown")), ("pausar y seguir", lambda: (qmp("stop"), time.sleep(0.2), qmp("cont"))), ("NMI", lambda: qmp("inject-nmi"))):
                hacer(); time.sleep(3)
                if largo() != antes: rescate = nombre; break
            print(f"    la despertó: {rescate}", flush=True)
            if not rescate: break
            antes, cambio = largo(), time.time()
        time.sleep(0.1)
    x = [l.split() for l in leer().split("\n")[:-1] if l.startswith("S ")]; q.kill(); q.wait(); global peor; peor = max([peor] + [int(l[2]) for l in x]); return len(x), atorones
for v in variantes:
    fin, vidas, total, atorados, peor = time.time() + minutos * 60, 0, 0, 0, 0
    while time.time() < fin:
        a, b = vida(v, fin); vidas += 1; total += a; atorados += b
        if not a: break
    print(f"\n######## {'Windows' if win else acel0} · {v}: {vidas} encendidos, {total} siestas, {atorados} perdidas · la más tardada en despertar, {peor} ms de más\n", flush=True)

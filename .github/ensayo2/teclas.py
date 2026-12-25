"""Temporal: ¿se pierden teclas o pulsaciones del botón de encendido? Un Linux mínimo las cuenta y las anuncia por un puerto."""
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
    acel, cpu, linea = acel0, "max" if acel0.startswith("tcg") else "host", ""
    for x in v.split("+"):
        if x == "sinirqchip": acel += ",kernel-irqchip=off"
        elif x == "sinhyperv": acel += ",hyperv=off"
        elif x.startswith("linea="): linea += " " + x[6:]
        elif x.startswith("cpu="): cpu = x[4:]
        else: linea += " " + x
    shutil.copy(motor + "/firmware/ovmf-linux-variables.fd", d + "/vars.fd"); dicho = d + "/dicho.log"; open(dicho, "w").close()
    q = subprocess.Popen([programa, "-L", datos, "-nodefaults", "-no-user-config", "-machine", "pc-q35-11.2,smm=off,hpet=off,vmport=off", "-accel", acel, "-cpu", cpu, "-smp", "cpus=4,sockets=1,cores=4,threads=1", "-m", "1024M", "-display", "none",
      "-qmp", "tcp:127.0.0.1:4457,server=on,wait=off", "-serial", "file:" + d + "/serie.log", "-chardev", "file,id=dicho,path=" + dicho, "-device", "isa-debugcon,iobase=0x402,chardev=dicho",
      "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={motor}/firmware/ovmf-linux-codigo.fd", "-drive", f"if=pflash,format=raw,unit=1,file={d}/vars.fd",
      "-kernel", nucleo, "-initrd", inicial, "-append", "console=ttyS0" + linea, "-global", "ICH9-LPC.disable_s3=1", "-global", "ICH9-LPC.disable_s4=1",
      "-netdev", "user,id=red", "-device", "virtio-net-pci,netdev=red,romfile=", "-device", "qemu-xhci,id=usb", "-device", "usb-tablet,bus=usb.0", "-object", "rng-builtin,id=azar", "-device", "virtio-rng-pci,rng=azar",
      "-device", "virtio-balloon-pci,id=globo", "-device", "virtio-vga", "-device", "ide-cd,bus=ide.0", "-device", "virtio-serial-pci"], env=env, stderr=open(d + "/error.log", "w"))
    for _ in range(100):
        try: s = socket.create_connection(("127.0.0.1", 4457)); break
        except OSError: time.sleep(0.1)
    s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1); f = s.makefile("rw"); f.readline()
    def qmp(que, **a):
        f.write(json.dumps({"execute": que, "arguments": a}) + "\n"); f.flush()
        while "event" in (r := json.loads(f.readline())): pass
        return r.get("return", r)
    qmp("qmp_capabilities"); leer = lambda: open(dicho, "rb").read().decode("utf8", "replace")
    tecla = lambda k, b: qmp("input-send-event", events=[{"type": "key", "data": {"down": b, "key": {"type": "qcode", "data": k}}}])
    t = time.time()
    while "LISTO" not in leer() and time.time() - t < (400 if "tcg" in acel else 60) and q.poll() is None: time.sleep(0.2)
    if "LISTO" not in leer(): print(f"{v}: no llegó a LISTO en {time.time() - t:.0f} s", open(d + "/serie.log", errors="replace").read()[-1500:], open(d + "/error.log").read()[-500:]); q.kill(); q.wait(); return 0, 0, 0, "sin arrancar"
    if v not in vistos: vistos[v] = 1; print(f"--- {v}"); print("\n".join(re.sub(r"^\[\s*[\d.]+\] ", "", l)[:180] for l in open(d + "/serie.log", encoding="utf8", errors="replace").read().split("\n") if re.search(r"x2apic|Hyper-V|clocksource: Switched|APIC timer|IR-|remapping|Hypervisor detected", l))[:2500])
    if "aparatos" not in vistos: vistos["aparatos"] = 1; print("\n".join(l for l in leer().split("\n") if l[:1] in "DLI"), flush=True)
    tiene = lambda: [tuple(map(int, l.split()[3:5])) for l in leer().split("\n")[:-1] if l.startswith("E ")]
    mandadas, perdidas, muerto = [], 0, ""; azar = random.Random(time.time()); lento = 0.0
    while time.time() < limite and not muerto:
        antes = len(tiene()); tanda = []
        for _ in range(azar.randint(1, 5)):
            if azar.random() < 0.4: qmp("system_powerdown"); tanda += [(116, 1), (116, 0)]
            k, c = azar.choice([("a", 30), ("b", 48), ("ret", 28), ("shift", 42)]); tecla(k, True); tecla(k, False); tanda += [(c, 1), (c, 0)]
            if azar.random() < 0.5: time.sleep(azar.random() * 0.02)
        t = time.time(); quiere = sorted(set(x for x in tanda if x[0] != 116)); 
        def faltan():
            hay = tiene()[antes:]; f = [x for x in set(tanda) if hay.count(x) < (tanda.count(x) if x[0] != 116 else 1)]; return f
        while (x := faltan()) and time.time() - t < 3: time.sleep(0.005)
        lento = max(lento, time.time() - t); mandadas += tanda
        if x:
            perdidas += 1; print(f"  {v}: faltó {x} de {tanda}", flush=True); time.sleep(1.5); a = len(tiene()); tecla("z", True); tecla("z", False); time.sleep(1.5); b = tiene()[a:]
            a = len(tiene()); qmp("system_powerdown"); time.sleep(1.5); c = tiene()[a:]
            if (44, 1) not in b: muerto += " teclado"
            if (116, 1) not in c: muerto += " botón"
            if muerto:
                time.sleep(6); print(f"  MUERTO:{muerto}\n" + "\n".join([l for l in leer().split("\n") if l.startswith("I ")][-14:]))
                for que in ("x-query-interrupt-controllers", "x-query-irq"): r = qmp(que); print((r.get("human-readable-text") or str(r))[:4200], flush=True)
    vivo = q.poll() is None; print("\n".join([l for l in leer().split("\n") if l.startswith("I ") and ("i8042" in l or "acpi" in l)][-2:])); q.kill(); q.wait(); return len(mandadas), perdidas, lento, muerto or ("" if vivo else "QEMU se cerró: " + open(d + "/error.log").read()[-300:])
vistos = {}
for v in variantes:
    fin, vidas, total, malas, muertes, lento = time.time() + minutos * 60, 0, 0, 0, 0, 0
    while time.time() < fin:
        a, b, c, m = vida(v, fin); vidas += 1; total += a; malas += b; muertes += bool(m); lento = max(lento, c)
        if m == "sin arrancar": break
    print(f"\n######## {'Windows' if win else acel0} · {v}: {vidas} encendidos, {total} eventos, {malas} tandas con pérdidas, {muertes} muertes · lo más lento {lento * 1000:.0f} ms\n", flush=True)

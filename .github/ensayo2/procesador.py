"""Temporal: en qué falla el núcleo con el hipervisor de Windows en los procesadores donde no arranca."""
import glob, json, os, re, shutil, socket, subprocess, sys, time
motor, iso, variantes = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]), sys.argv[3:]
d = os.path.join(os.environ["RUNNER_TEMP"], "v"); os.makedirs(d, exist_ok=True)
sys.stdout.reconfigure(encoding="utf8", errors="replace")
print(subprocess.run(["powershell", "-Command", "(Get-CimInstance Win32_Processor).Name; [Environment]::OSVersion.Version.ToString()"], capture_output=True, text=True).stdout, flush=True)
subprocess.run(["7z", "e", "-y", f"-o{d}", iso, "images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"], check=True, stdout=subprocess.DEVNULL)
with open(iso, "rb") as f: f.seek(16 * 2048 + 40); etiqueta = f.read(32).decode().strip()
print("etiqueta", etiqueta, flush=True)
AMPLIADO = r"\x1b\[[0-9;?]*[ -/]*[@-~]|\x1b[()][A-Z0-9]|\r"
METAS = [("núcleo", "Linux version"), ("initrd", "Reached target .*[Ii]nitrd|initrd-root-device"), ("cambio de raíz", "Switching root|Switching Root"), ("política", "Successfully loaded SELinux policy"),
  ("systemd", r"systemd \d+.* running in system mode"), ("trabajos", "Queued start job|Reached target .*Swap|Listening on"), ("sistema", "Reached target .*basic|Reached target .*Basic"), ("etapa 2", "zram0: detected capacity|i801_smbus|pcspkr|PC Speaker"), ("instalador", "Starting installer|anaconda .*started|anaconda.*Xwayland|Xwayland")]
def probar(nombre):
    acel, cpu, n, extra, linea = "whpx", "host", 4, True, ""
    consola, puerto, ply, sonido, teclas = "console=ttyS0,115200", True, "plymouth.enable=0 rd.plymouth=0 ", False, []
    for x in nombre.split(";"):
        if x == "sinhyperv": acel += ",hyperv=off"
        elif x == "sinirqchip": acel += ",kernel-irqchip=off"
        elif x == "uno": n = 1
        elif x == "dos": n = 2
        elif x == "pelon": extra = False
        elif x == "tty0": consola = "console=ttyS0,115200 console=tty0"
        elif x == "solotty0": consola, puerto = "", False
        elif x == "plymouth": ply = ""
        elif x == "sonido": sonido = True
        elif x == "num": teclas = ["num_lock"]
        elif x == "scroll": teclas = ["scroll_lock"]
        elif x == "tcg": acel, cpu = "tcg,thread=multi", "max"
        elif x.startswith("cpu="): cpu = x[4:]
        elif x.startswith("linea="): linea = " " + x[6:]
    shutil.copy(motor + "/firmware/ovmf-linux-variables.fd", d + "/vars.fd"); serie = d + "/serie.log"
    if os.path.exists(serie): os.remove(serie)
    lista = [motor + "/qemu-system-x86_64.exe", "-L", motor + "/datos", "-nodefaults", "-no-user-config", "-machine", "q35,smm=off,hpet=off,vmport=off", "-accel", acel, "-cpu", cpu,
      "-smp", f"cpus={n},sockets=1,cores={n},threads=1", "-m", "6144M", "-display", "none", "-qmp", "tcp:127.0.0.1:4455,server=on,wait=off", "-serial", "file:" + serie,
      "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={motor}/firmware/ovmf-linux-codigo.fd", "-drive", f"if=pflash,format=raw,unit=1,file={d}/vars.fd",
      "-kernel", d + "/vmlinuz", "-initrd", d + "/initrd.img", "-append", f"inst.stage2=hd:LABEL={etiqueta} inst.text {consola} ignore_loglevel sysrq_always_enabled=1 {ply}systemd.show_status=1{linea}",
      "-drive", f"if=none,id=iso,format=raw,media=cdrom,readonly=on,file={iso}", "-device", "ide-cd,drive=iso,bus=ide.0", "-netdev", "user,id=red", "-device", "virtio-net-pci,netdev=red,romfile=", "-device", "virtio-vga"]
    if extra: lista += ["-device", "qemu-xhci,id=usb", "-device", "usb-tablet,bus=usb.0", "-object", "rng-builtin,id=azar", "-device", "virtio-rng-pci,rng=azar", "-device", "virtio-balloon-pci,id=globo",
      "-device", "virtio-serial-pci,id=serie", "-chardev", "qemu-vdagent,id=agente,name=vdagent,clipboard=on,mouse=off", "-device", "virtserialport,bus=serie.0,chardev=agente,name=com.redhat.spice.0"]
    if sonido: lista += ["-audiodev", "none,id=sonido", "-device", "ich9-intel-hda", "-device", "hda-output,audiodev=sonido"]
    t = time.time(); q = subprocess.Popen(lista, stderr=open(d + "/error.log", "w"))
    for _ in range(100):
        try: s = socket.create_connection(("127.0.0.1", 4455)); break
        except OSError:
            if q.poll() is not None: break
            time.sleep(0.1)
    if q.poll() is not None: print(f"\n######## {nombre}: QEMU NO ABRE · {open(d + '/error.log').read()[-300:]}", flush=True); return
    f = s.makefile("rw"); f.readline()
    def qmp(que, **datos):
        f.write(json.dumps({"execute": que, "arguments": datos}) + "\n"); f.flush()
        while True:
            r = json.loads(f.readline() or '{"return": 0}')
            if "event" not in r: return r.get("return", r)
    qmp("qmp_capabilities")
    leer = lambda: re.sub(AMPLIADO, "", open(serie, "rb").read().decode("utf8", "replace")) if os.path.exists(serie) else ""
    vistas, largo, cambio = [], 0, time.time()
    while time.time() - t < 420:
        time.sleep(1); x = leer()
        for tecla in teclas: qmp("send-key", keys=[{"type": "qcode", "data": tecla}])
        for m, patron in METAS:
            if m not in [v[0] for v in vistas] and re.search(patron, x): vistas.append((m, round(time.time() - t)))
        if len(x) != largo: largo, cambio = len(x), time.time()
        if vistas and vistas[-1][0] in ("instalador", "etapa 2" if "tty0" in nombre else "") or time.time() - cambio > 45 or "end Kernel panic" in x or q.poll() is not None: break
    bien = bool(vistas) and vistas[-1][0] in ("instalador", "etapa 2")
    print(f"\n######## {nombre}: {'LLEGA' if bien else 'SE ATORA'} en {round(time.time() - t)} s · " + " · ".join(f"{a} {b} s" for a, b in vistas), flush=True)
    texto = leer()
    if nombre == "app" or not bien:
        print("--- lo que dijo el núcleo\n" + "\n".join(l[:230] for l in texto.split("\n") if re.search(r"[Ee]xec|init|panic|FPU|xsave|xstate|microcode|smpboot: CPU0|Hyper|segfault|trap|error|BUG|WARN|RIP|Comm:|[Uu]npack|x86/|shadow|LAM|FRED|unsupported|MSR", l))[:9000], flush=True)
    if False:
        print("--- últimas líneas\n" + "\n".join(leer().split("\n")[-14:])[-2200:]); corte = len(leer())
        for tecla in "wlt":
            qmp("send-key", keys=[{"type": "qcode", "data": k} for k in ("alt", "sysrq", tecla)]); time.sleep(6 if tecla != "t" else 25)
        x = leer()[corte:]; print("--- procesos parados y procesadores\n" + x.split("sysrq: Show State\n")[0][:6000])
        m = re.search(r"task:systemd\s.*?(?=\n[^\n]*task:)", x, re.S); print("--- PID 1\n" + (m[0][:2500] if m else "no lo encontré; llegaron %d letras" % len(x)))
        x2 = leer(); time.sleep(3); print("--- relojes\n" + "\n".join(l for l in x2.split("\n") if re.search("clocksource|Hyper-V|hyperv|tsc:|Hypervisor|lapic|APIC timer|crng|rcu.*stall|x2apic", l))[:2500])
    print("--- QEMU:", open(d + "/error.log").read()[-400:].replace(motor, ""), flush=True)
    q.kill(); q.wait(); time.sleep(2)
for v in variantes: probar(v)


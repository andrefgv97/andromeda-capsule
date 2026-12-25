"""Temporal: enciende el instalador muchas veces como lo hace la app (dos cápsulas a la vez) y, si se atora, pide al núcleo qué hace cada proceso."""
import base64, functools, http.server, io, json, os, re, shutil, socket, struct, subprocess, sys, threading, time
motor, iso, minutos, juntas = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]), float(sys.argv[3]), int(sys.argv[4])
variantes = sys.argv[5:] or ["normal"]
win = os.name == "nt"; sys.stdout.reconfigure(encoding="utf8", errors="replace")
d = os.path.join(os.environ["RUNNER_TEMP"], "c"); os.makedirs(d, exist_ok=True)
subprocess.run(["7z", "e", "-y", f"-o{d}", iso, "images/pxeboot/vmlinuz", "images/pxeboot/initrd.img", "ks.cfg"], check=True, stdout=subprocess.DEVNULL)
env = {**os.environ, "QEMU_MODULE_DIR": motor + "/lib/qemu"}
programa, datos, acel, img = (motor + "/qemu-system-x86_64.exe", motor + "/datos", "whpx", motor + "/qemu-img.exe") if win else (motor + "/bin/qemu-system-x86_64", motor + "/share/qemu", os.environ.get("ACEL", "kvm"), motor + "/bin/qemu-img")
class Mudo(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
os.makedirs(d + "/web", exist_ok=True); shutil.copy(d + "/ks.cfg", d + "/web/ks.cfg")
web = http.server.ThreadingHTTPServer(("127.0.0.1", 8099), functools.partial(Mudo, directory=d + "/web")); threading.Thread(target=web.serve_forever, daemon=True).start()
with open(iso, "rb") as f: f.seek(16 * 2048 + 40); etiqueta = f.read(32).decode().strip()
candado, cuentas = threading.Lock(), {v: [0, 0, []] for v in variantes}
def di(x):
    with candado: print(x, flush=True)
class VNC:
    """Pide cuadros sin parar, como la ventana de la app."""
    def __init__(s, puerto):
        s.c = socket.create_connection(("127.0.0.1", puerto)); s.n(12); s.c.sendall(b"RFB 003.008\n"); s.n(s.n(1)[0]); s.c.sendall(b"\1"); s.n(4); s.c.sendall(b"\1"); x = s.n(24); s.n(struct.unpack(">I", x[20:24])[0])
        s.c.sendall(struct.pack(">BBHii", 2, 0, 2, 0, -223)); threading.Thread(target=s.tirar, daemon=True).start(); threading.Thread(target=s.pedir, daemon=True).start()
    def n(s, k):
        b = b""
        while len(b) < k:
            x = s.c.recv(k - len(b))
            if not x: raise EOFError
            b += x
        return b
    def pedir(s):
        try:
            while True: s.c.sendall(struct.pack(">BBHHHH", 3, 1, 0, 0, 65535, 65535)); time.sleep(0.016)
        except OSError: pass
    def tirar(s):
        try:
            while s.c.recv(1 << 20): pass
        except OSError: pass
def cápsula(k):
    c = f"{d}/{k}"; os.makedirs(c, exist_ok=True); serie, puerto, vuelta = c + "/serie.log", 4460 + k, k
    leer = lambda: re.sub(r"\x1b\[[0-9;?]*[ -/]*[@-~]|\r", "", open(serie, "rb").read().decode("utf8", "replace")) if os.path.exists(serie) else ""
    fin = time.time() + minutos * 60
    while time.time() < fin:
        v = variantes[vuelta % len(variantes)]; vuelta += 1
        for x in (serie, c + "/disco.qcow2"):
            if os.path.exists(x): os.remove(x)
        subprocess.run([img, "create", "-q", "-f", "qcow2", c + "/disco.qcow2", "64G"], check=True, env=env); shutil.copy(motor + "/firmware/ovmf-linux-variables.fd", c + "/vars.fd")
        q = subprocess.Popen([programa, "-L", datos, "-nodefaults", "-no-user-config", "-machine", "pc-q35-11.2,smm=off,hpet=off,vmport=off", "-accel", acel, "-cpu", "host,-amx-tile,-amx-int8,-amx-bf16,-amx-fp16,-amx-complex,-xfd" if win else "max" if acel == "tcg" else "host",
          "-smp", "cpus=4,sockets=1,cores=4,threads=1", "-m", "5120M", "-rtc", "base=utc", "-global", "ICH9-LPC.disable_s3=1", "-global", "ICH9-LPC.disable_s4=1", "-qmp", f"tcp:127.0.0.1:{puerto},server=on,wait=off", "-serial", "file:" + serie,
          "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={motor}/firmware/ovmf-linux-codigo.fd", "-drive", f"if=pflash,format=raw,unit=1,file={c}/vars.fd",
          "-drive", f"if=none,id=disco,format=qcow2,discard=unmap,detect-zeroes=unmap,file={c}/disco.qcow2", "-device", "virtio-blk-pci,drive=disco,serial=andromeda,bootindex=1",
          "-drive", f"if=none,id=iso,format=raw,media=cdrom,readonly=on,file={iso}", "-device", "ide-cd,id=lector,drive=iso,bus=ide.0,bootindex=2", "-netdev", "user,id=red", "-device", "virtio-net-pci,netdev=red,romfile=",
          "-device", "qemu-xhci,id=usb", "-device", "usb-tablet,bus=usb.0", "-object", "rng-builtin,id=azar", "-device", "virtio-rng-pci,rng=azar", "-device", "virtio-balloon-pci,id=globo",
          "-device", "virtio-vga,xres=1920,yres=1080,max_outputs=1", "-vnc", f"127.0.0.1:{20 + k},non-adaptive=on,lock-key-sync=off,key-delay-ms=0", "-device", "virtio-serial-pci,id=serie", "-chardev", "qemu-vdagent,id=agente,name=vdagent,clipboard=on,mouse=off",
          "-device", "virtserialport,bus=serie.0,chardev=agente,name=com.redhat.spice.0", "-kernel", d + "/vmlinuz", "-initrd", d + "/initrd.img",
          "-append", f"inst.stage2=hd:LABEL={etiqueta} inst.ks=http://10.0.2.2:8099/ks.cfg console=ttyS0 console=tty0 sysrq_always_enabled=1" + (" plymouth.enable=0 rd.plymouth=0" if "sinply" in v else "") + (" nomodeset" if "nomodeset" in v else "") + (" hv_nopvspin" if "nopvspin" in v else "")], env=env, stderr=open(c + "/error.log", "w"))
        for _ in range(100):
            try: VNC(5920 + k); break
            except (OSError, EOFError): time.sleep(0.2)
        t, largo, cambio, paso = time.time(), 0, time.time(), False
        while q.poll() is None:
            time.sleep(0.5); x = leer(); i = x.find("Successfully loaded SELinux policy")
            if i >= 0 and re.search(r"systemd\[1\]: (systemd \d+|Detected|Hostname|Queued)|zram0", x[i:]): paso = True; break
            if len(x) != largo: largo, cambio = len(x), time.time()
            if time.time() - cambio > (75 if acel != "tcg" else 400) or "end Kernel panic" in x: break
        if paso: cuentas[v][0] += 1; cuentas[v][2].append(time.time() - t); q.kill(); q.wait(); continue
        cuentas[v][1] += 1; x = leer(); s = [f"\n######## cápsula {k}, {v}: SE ATORÓ a los {time.time() - t:.0f} s (salió con {q.poll()})", *(l[:200] for l in x.split("\n")[-9:]), open(c + "/error.log").read()[-400:]]
        try:
            con = socket.create_connection(("127.0.0.1", puerto)); con.settimeout(20); f = con.makefile("rw"); f.readline()
            def qmp(que, **a):
                f.write(json.dumps({"execute": que, "arguments": a}) + "\n"); f.flush()
                while "event" in (r := json.loads(f.readline())): pass
                return r
            qmp("qmp_capabilities")
            try:
                from PIL import Image
                qmp("screendump", filename=c + "/foto.ppm"); m = Image.open(c + "/foto.ppm").convert("L"); m.thumbnail((960, 960)); b = io.BytesIO(); m.save(b, "JPEG", quality=40); s.append("FOTO " + base64.b64encode(b.getvalue()).decode())
            except Exception as e: s.append(f"sin foto: {e}")
            teclas = lambda *t: qmp("send-key", keys=[{"type": "qcode", "data": y} for y in t])
            for tecla, espera in (("9", 1), ("l", 4), ("w", 5), ("q", 6), ("t", 60)): teclas("alt", "sysrq", tecla); time.sleep(espera)
            y = leer()[len(x):]; tareas = re.findall(r"task:(\S+)\s+state:(\S)[^\n]*pid:(\d+)", y); s.append(f"--- el núcleo contestó {len(y)} letras; procesos: " + " ".join(f"{a}({b},{n})" for a, b, n in tareas if int(n) == 1 or int(n) > 150)[:3500])
            de = lambda nombre: re.search(rf"task:{nombre}[^\n]*(?:\n(?!.*task:)[^\n]*)*", y)
            for nombre in (r"\S+\s+state:\S[^\n]*pid:1\s", "plymouthd", "systemd-vconsol", "setfont", "loadkeys", r"\S+\s+state:D"):
                m = de(nombre); s.append(f"--- {nombre}:\n" + (m[0][:3000] if m else "no está"))
            i = y.find("NMI backtrace"); s.append("--- procesadores:\n" + (y[i:i + 5000] if i >= 0 else "sin respuesta"))
            for nombre, t2 in (("Ctrl+Q", ("ctrl", "q")), ("Bloq Despl", ("scroll_lock",)), ("Entrar", ("ret",)), ("Escape", ("esc",)), ("Alt+F2", ("alt", "f2"))):
                n = len(leer()); teclas(*t2); time.sleep(6); y2 = leer()[n:]
                if "systemd[1]" in y2: s.append(f"--- REVIVIÓ con {nombre}: {y2[:600]}"); break
            else: s.append("--- ninguna tecla lo revive")
        except Exception as e: s.append(f"--- QMP: {e!r}")
        di("\n".join(s)); q.kill(); q.wait()
hilos = [threading.Thread(target=cápsula, args=(k,)) for k in range(juntas)]
for h in hilos: h.start(); time.sleep(4)
for h in hilos: h.join()
for v, (bien, mal, t) in cuentas.items(): t.sort(); print(f"######## TOTAL {'Windows' if win else acel} · {v}: {bien} bien, {mal} atoradas · mediana {t[len(t) // 2] if t else 0:.0f} s · más lenta {t[-1] if t else 0:.0f} s")

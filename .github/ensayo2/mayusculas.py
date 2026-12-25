"""Temporal: instala Andromeda Linux sin la app, teclea textos con mayúsculas y compara lo que llega al núcleo con lo que recibe la terminal."""
import functools, http.server, json, os, random, re, shutil, socket, struct, subprocess, sys, threading, time
motor, iso, minutos = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]), float(sys.argv[3])
win = os.name == "nt"; sys.stdout.reconfigure(encoding="utf8", errors="replace")
d = os.path.join(os.environ["RUNNER_TEMP"], "a"); salida = os.path.abspath("salida"); os.makedirs(d, exist_ok=True); os.makedirs(salida, exist_ok=True)
subprocess.run(["7z", "e", "-y", f"-o{d}", iso, "images/pxeboot/vmlinuz", "images/pxeboot/initrd.img", "ks.cfg"], check=True, stdout=subprocess.DEVNULL)
env = {**os.environ, "QEMU_MODULE_DIR": motor + "/lib/qemu"}
programa, datos, acel, img = (motor + "/qemu-system-x86_64.exe", motor + "/datos", "whpx", motor + "/qemu-img.exe") if win else (motor + "/bin/qemu-system-x86_64", motor + "/share/qemu", "kvm", motor + "/bin/qemu-img")
VIGIA = r'''
import glob, os, re, select, struct, subprocess, sys, threading, time
s = open("/dev/ttyS0", "w", buffering=1)
def di(x): s.write(x + "\n")
def diario():
    p = subprocess.Popen(["journalctl", "-f", "-n", "0", "-o", "short-monotonic"], stdout=subprocess.PIPE, text=True, errors="replace")
    for l in p.stdout:
        if re.search("power key|logout|shutdown|ksmserver|kwin|libinput|i8042|atkbd|powerdevil|plasma-", l, re.I): di("J " + l.strip()[:300])
threading.Thread(target=diario, daemon=True).start()
def cuentas():
    while True:
        t = open("/proc/interrupts").read(); suma = lambda n: sum(int(x) for x in (re.search(rf"^\s*{n}:((?:\s+\d+)+)", t, re.M) or [0, "0"])[1].split())
        saludo = subprocess.run(["pgrep", "-f", "ksmserver-logout-greeter"], capture_output=True, text=True).stdout.split()
        di(f"V {open('/proc/uptime').read().split()[0]} irq1={suma(1)} irq9={suma(9)} dialogo={len(saludo)} carga={os.getloadavg()[0]}"); time.sleep(0.4)
threading.Thread(target=cuentas, daemon=True).start()
def entregas():
    import base64
    while True:
        if os.path.exists("/tmp/listo"):
            os.remove("/tmp/listo"); di("T " + base64.b64encode(open("/tmp/x.txt", "rb").read()).decode()); os.remove("/tmp/x.txt")
        time.sleep(0.3)
threading.Thread(target=entregas, daemon=True).start()
abiertos = {}
while True:
    for r in glob.glob("/dev/input/event*"):
        if r not in abiertos:
            try: n = open("/sys/class/input/" + r.split("/")[-1] + "/device/name").read().strip(); abiertos[r] = (os.open(r, os.O_RDONLY | os.O_NONBLOCK), n); di(f"D {r} {n}")
            except OSError as e: di(f"D {r} {e}"); abiertos[r] = (-1, "")
    f = {h: n for h, n in abiertos.values() if h >= 0}
    for h in select.select(list(f), [], [], 2)[0]:
        try: b = os.read(h, 24 * 64)
        except OSError: continue
        for i in range(0, len(b), 24):
            _, _, tipo, codigo, valor = struct.unpack("qqHHi", b[i:i + 24])
            if tipo == 1 and valor != 2: di(f"E {codigo} {valor} {f[h]}")
'''
KS = open(d + "/ks.cfg", encoding="utf8").read() + r'''
lang es_MX.UTF-8
keyboard --xlayouts=us
timezone America/Mexico_City --utc
ignoredisk --only-use=vda
zerombr
clearpart --all --initlabel
autopart
rootpw --lock
user --name=piloto --gecos=Piloto --groups=wheel --password=piloto --plaintext
poweroff

%post
mkdir -p /etc/plasmalogin.conf.d /etc/sddm.conf.d /etc/xdg/autostart
printf '[Autologin]\nUser=piloto\nSession=plasma\n' | tee /etc/plasmalogin.conf.d/zz-prueba.conf > /etc/sddm.conf.d/zz-prueba.conf
rm -f /etc/xdg/autostart/bazzite-announcement.desktop /home/piloto/.config/autostart/bazzite-portal.desktop /var/home/piloto/.config/autostart/bazzite-portal.desktop
cat > /etc/vigia.py <<'GUION'
''' + VIGIA + r'''
GUION
printf '[Unit]\nDescription=Vigia\n[Service]\nExecStart=/usr/bin/python3 /etc/vigia.py\nRestart=always\n[Install]\nWantedBy=multi-user.target\n' > /etc/systemd/system/vigia.service
mkdir -p /etc/systemd/system/multi-user.target.wants; ln -s /etc/systemd/system/vigia.service /etc/systemd/system/multi-user.target.wants/vigia.service
cat > /etc/consola.sh <<'GUION'
#!/bin/bash
for _ in $(seq 1 60); do pgrep -x plasmashell > /dev/null && break; sleep 2; done
sleep 25
pkill -f org.andromeda.despegue; pkill -i -f 'yafti|plasma-welcome|steam'
(konsole || ptyxis --new-window) > /dev/null 2>&1 &
sleep 6
echo LISTA > /tmp/lista
GUION
printf '[Desktop Entry]\nType=Application\nName=Consola\nExec=/usr/bin/bash /etc/consola.sh\n' > /etc/xdg/autostart/consola.desktop
exit 0
%end
'''
os.makedirs(d + "/web", exist_ok=True); open(d + "/web/ks.cfg", "w", encoding="utf8", newline="\n").write(KS)
class Mudo(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
web = http.server.ThreadingHTTPServer(("127.0.0.1", 8099), functools.partial(Mudo, directory=d + "/web")); threading.Thread(target=web.serve_forever, daemon=True).start()
with open(iso, "rb") as f: f.seek(16 * 2048 + 40); etiqueta = f.read(32).decode().strip()
subprocess.run([img, "create", "-q", "-f", "qcow2", d + "/disco.qcow2", "64G"], check=True, env=env); shutil.copy(motor + "/firmware/ovmf-linux-variables.fd", d + "/vars.fd")
serie = d + "/serie.log"
def encender(*mas):
    if os.path.exists(serie): os.remove(serie)
    q = subprocess.Popen([programa, "-L", datos, "-nodefaults", "-no-user-config", "-machine", "pc-q35-11.2,smm=off,hpet=off,vmport=off", "-accel", acel, "-cpu", "host,-amx-tile,-amx-int8,-amx-bf16,-amx-fp16,-amx-complex,-xfd" if win else "host",
      "-smp", "cpus=4,sockets=1,cores=4,threads=1", "-m", "8192M", "-rtc", "base=utc", "-global", "ICH9-LPC.disable_s3=1", "-global", "ICH9-LPC.disable_s4=1", "-qmp", "tcp:127.0.0.1:4458,server=on,wait=off", "-serial", "file:" + serie,
      "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={motor}/firmware/ovmf-linux-codigo.fd", "-drive", f"if=pflash,format=raw,unit=1,file={d}/vars.fd",
      "-drive", f"if=none,id=disco,format=qcow2,discard=unmap,detect-zeroes=unmap,file={d}/disco.qcow2", "-device", "virtio-blk-pci,drive=disco,serial=andromeda,bootindex=1",
      "-drive", f"if=none,id=iso,format=raw,media=cdrom,readonly=on,file={iso}", "-device", "ide-cd,id=lector,drive=iso,bus=ide.0,bootindex=2", "-netdev", "user,id=red", "-device", "virtio-net-pci,netdev=red,romfile=",
      "-device", "qemu-xhci,id=usb", "-device", "usb-tablet,bus=usb.0", "-object", "rng-builtin,id=azar", "-device", "virtio-rng-pci,rng=azar", "-device", "virtio-balloon-pci,id=globo",
      "-device", "virtio-vga,xres=1920,yres=1080,max_outputs=1", "-vnc", "127.0.0.1:7,non-adaptive=on,lock-key-sync=off,key-delay-ms=0", "-device", "virtio-serial-pci,id=serie", "-chardev", "qemu-vdagent,id=agente,name=vdagent,clipboard=on,mouse=off",
      "-device", "virtserialport,bus=serie.0,chardev=agente,name=com.redhat.spice.0", *mas], env=env, stderr=open(d + "/error.log", "w"))
    for _ in range(200):
        try: s = socket.create_connection(("127.0.0.1", 4458)); break
        except OSError: time.sleep(0.1)
    f = s.makefile("rw"); f.readline()
    def qmp(que, **a):
        f.write(json.dumps({"execute": que, "arguments": a}) + "\n"); f.flush()
        while "event" in (r := json.loads(f.readline())): pass
        return r.get("return", r)
    qmp("qmp_capabilities"); return q, qmp
leer = lambda: re.sub(r"\x1b\[[0-9;?]*[ -/]*[@-~]|\r", "", open(serie, "rb").read().decode("utf8", "replace")) if os.path.exists(serie) else ""
t = time.time(); q, qmp = encender("-kernel", d + "/vmlinuz", "-initrd", d + "/initrd.img", "-append", f"inst.stage2=hd:LABEL={etiqueta} inst.ks=http://10.0.2.2:8099/ks.cfg console=ttyS0 console=tty0")
while q.poll() is None and time.time() - t < 3600: time.sleep(2)
print(f"instalación: {time.time() - t:.0f} s, salió con {q.poll()}, disco de {os.path.getsize(d + '/disco.qcow2') / 1e9:.1f} GB", flush=True)
if q.poll() != 0: print(leer()[-3000:]); q.kill(); sys.exit(1)
q, qmp = encender(*(["-device", "virtio-keyboard-pci"] if "virtio" in sys.argv else [])); t = time.time()
while time.time() - t < 600 and "dialogo=" not in leer(): time.sleep(1)
print(f"el vigía habla a los {time.time() - t:.0f} s", flush=True); time.sleep(110)
class VNC:
    """Lo justo para cambiar el tamaño de la pantalla, como hace la ventana de la app."""
    def __init__(s):
        s.c = socket.create_connection(("127.0.0.1", 5907)); s.n(12); s.c.sendall(b"RFB 003.008\n"); s.n(s.n(1)[0]); s.c.sendall(b"\1"); s.n(4); s.c.sendall(b"\1"); x = s.n(24); s.n(struct.unpack(">I", x[20:24])[0])
        s.c.sendall(struct.pack(">BBHiii", 2, 0, 3, 0, -308, -223)); s.pedir(); threading.Thread(target=s.tirar, daemon=True).start()
    def n(s, k):
        b = b""
        while len(b) < k:
            x = s.c.recv(k - len(b))
            if not x: raise EOFError
            b += x
        return b
    def pedir(s): s.c.sendall(struct.pack(">BBHHHH", 3, 1, 0, 0, 65535, 65535))
    def tirar(s):
        while s.c.recv(1 << 20): pass
    def tamano(s, a, b): s.c.sendall(struct.pack(">BBHHBBIHHHHI", 251, 0, a, b, 1, 0, 0, 0, 0, a, b, 0))
v = VNC(); v.tamano(920, 724); time.sleep(8)

import base64, difflib, random
TECLAS = {}
for c, k in zip("abcdefghijklmnopqrstuvwxyz1234567890", "abcdefghijklmnopqrstuvwxyz1234567890"): TECLAS[c] = (k, 0)
for c in "abcdefghijklmnopqrstuvwxyz": TECLAS[c.upper()] = (c, 1)
for c, k in zip("!@#$%^&*()", "1234567890"): TECLAS[c] = (k, 1)
for k, a, b in (("minus", "-", "_"), ("equal", "=", "+"), ("semicolon", ";", ":"), ("comma", ",", "<"), ("dot", ".", ">"), ("slash", "/", "?")): TECLAS[a], TECLAS[b] = (k, 0), (k, 1)
TECLAS[" "], TECLAS["\n"] = ("spc", 0), ("ret", 0)
def evento(k, b): qmp("input-send-event", events=[{"type": "key", "data": {"down": bool(b), "key": {"type": "qcode", "data": k}}}])
def escribir(texto, ms):
    for c in texto:
        k, m = TECLAS[c]
        if m: evento("shift", 1)
        evento(k, 1); time.sleep(ms / 1000); evento(k, 0)
        if m: evento("shift", 0)
        time.sleep(0.001)
def foto(nombre):
    from PIL import Image; import io
    qmp("screendump", filename=f"{salida}/{nombre}.ppm"); time.sleep(0.3); m = Image.open(f"{salida}/{nombre}.ppm").convert("L"); m.thumbnail((640, 640)); b = io.BytesIO(); m.save(b, "JPEG", quality=45); print(f"FOTO {nombre} {base64.b64encode(b.getvalue()).decode()}", flush=True)
foto("escritorio"); print("\n".join(l for l in leer().split("\n") if l.startswith("D ")), flush=True)
azar = random.Random(7); fin, vuelta = time.time() + minutos * 60, 0; cuenta = {}
while time.time() < fin and q.poll() is None:
    vuelta += 1; ms = (20, 45, 90)[vuelta % 3]
    texto = "\n".join("".join(azar.choice("abcdefghijklm" * 2 + "ABCDEFGH" * 3 + "()_:?-/. ") for _ in range(60)) for _ in range(4)) + "\n"
    antes = len(leer()); escribir("\n cat > /tmp/x.txt\n", 60); time.sleep(1); marca = len(leer()); escribir(texto, ms); time.sleep(1.5); llegaron = [tuple(l.split()[1:3]) for l in leer()[marca:].split("\n") if l.startswith("E ")]
    evento("ctrl", 1); evento("d", 1); time.sleep(0.06); evento("d", 0); evento("ctrl", 0); time.sleep(0.5); escribir(" touch /tmp/listo\n", 60)
    t = time.time(); r = None
    while time.time() - t < 15 and not r: time.sleep(0.3); r = re.search(r"^T (\S*)\s*$", leer()[marca:], re.M)
    quiere = sum(2 + 2 * TECLAS[c][1] for c in texto); dado = base64.b64decode(r[1]).decode("utf8", "replace") if r else None
    x = cuenta.setdefault(ms, [0, 0, 0, 0]); x[0] += 1; x[1] += len(llegaron) != quiere; x[2] += dado != texto; x[3] += sum(a != b for a, b in zip(dado or "", texto))
    if dado != texto and x[2] <= 6:
        i = next((i for i, (a, b) in enumerate(zip(dado or "", texto)) if a != b), 0)
        print(f"######## vuelta {vuelta}, {ms} ms: al núcleo llegaron {len(llegaron)} de {quiere} avisos; la terminal recibió {'nada' if dado is None else 'otra cosa'}\n   quería {texto[max(0, i - 25):i + 40]!r}\n   recibió {(dado or '')[max(0, i - 25):i + 40]!r}", flush=True)
        if dado is None: foto(f"vuelta-{vuelta}"); evento("ctrl", 1); evento("c", 1); time.sleep(0.06); evento("c", 0); evento("ctrl", 0)
    if len(llegaron) != quiere and x[1] <= 3: print(f"######## vuelta {vuelta}, {ms} ms: al núcleo llegaron {len(llegaron)} de {quiere}", flush=True)
print(f"\n######## TOTAL {'Windows' if win else 'KVM'} {sys.argv[4:]}: " + " · ".join(f"a {ms} ms por tecla: {a} textos de 244 letras, {b} con avisos perdidos antes del núcleo, {c} mal en la terminal ({d} letras)" for ms, (a, b, c, d) in sorted(cuenta.items())))
q.kill()

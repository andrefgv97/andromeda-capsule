"""Temporal: instala Windows 11 sin la app, con variantes de los argumentos de QEMU, para ver cuál se congela."""
import base64, glob, hashlib, io, json, os, re, shutil, socket, subprocess, sys, time
from PIL import Image
variante, motor, iso, guion = sys.argv[1:]
d = os.path.join(os.environ["RUNNER_TEMP"], "v"); os.makedirs(d + "/tpm"); os.makedirs(d + "/cd")
inicio = time.time()
def decir(*x): print(f"[{int(time.time() - inicio):5d} s]", *x, flush=True)
modelo = re.search(r"model name\s*: (.*)", open("/proc/cpuinfo").read())[1]
decir(variante, "·", modelo, "·", os.uname().release)

# El autounattend de la prueba grande, pero al llegar al escritorio solo apaga.
fuente = open(guion, encoding="utf8").read()
xml = re.search(r'"autounattend\.xml"\), `(<\?xml.*?)`\);', fuente, re.S)[1]
comun = re.search(r"const comun = '(.*?)';", fuente)[1]; idioma = re.search(r'const idioma = "(.*?)";', fuente)[1]
xml = xml.replace("${comun}", comun).replace("${idioma}", idioma)
xml = re.sub(r"<CommandLine>.*?</CommandLine>", "<CommandLine>shutdown /s /t 10</CommandLine>", xml, flags=re.S)
open(d + "/cd/autounattend.xml", "w", encoding="utf8").write(xml)
subprocess.run(["xorriso", "-as", "mkisofs", "-quiet", "-J", "-r", "-V", "RESPUESTAS", "-o", d + "/respuestas.iso", d + "/cd"], check=True)

env = {**os.environ, "QEMU_MODULE_DIR": motor + "/lib/qemu"}
subprocess.run([motor + "/bin/qemu-img", "create", "-q", "-f", "qcow2", d + "/disco.qcow2", "64G"], check=True, env=env)
shutil.copy(motor + "/firmware/ovmf-variables.fd", d + "/vars.fd")
tpm = subprocess.Popen([motor + "/bin/swtpm", "socket", "--tpm2", "--tpmstate", f"dir={d}/tpm", "--ctrl", f"type=unixio,path={d}/tpm.sock", "--terminate"], env=env)
while not os.path.exists(d + "/tpm.sock"): time.sleep(0.05)

HV = "host,hv_relaxed,hv_vapic,hv_spinlocks=0x1fff,hv_vpindex,hv_synic,hv_time,hv_stimer,hv_frequencies"
maquina, cpu, disco, tarjeta = "pc-q35-11.2,smm=off,hpet=off,vmport=off", HV, "discard=unmap,detect-zeroes=unmap,", ["ide-hd,drive=disco,bus=ide.2,serial=andromeda,rotation_rate=1,bootindex=1"]
virtio, usb, rtc, hilos = True, True, "base=localtime,driftfix=slew", 4
if variante == "sin-hv": cpu = "host"
if variante == "hv-minimo": cpu = "host,hv_relaxed,hv_vapic,hv_spinlocks=0x1fff,hv_time"
if variante == "sin-stimer": cpu = HV.replace(",hv_stimer", "")
if variante == "hv-todo": cpu = HV + ",hv_runtime,hv_reset,hv_ipi,hv_tlbflush,hv_reenlightenment"
if variante == "sin-anidar": cpu = HV + (",-svm" if "AMD" in modelo else ",-vmx")
if variante == "sin-discard": disco = ""
if variante == "nvme": tarjeta = ["nvme,drive=disco,serial=andromeda,bootindex=1"]
if variante == "sin-virtio": virtio = False
if variante == "sin-usb": usb = False
if variante == "con-hpet": maquina = maquina.replace("hpet=off", "hpet=on")
if variante == "sin-slew": rtc = "base=localtime"
if variante == "dos-cpu": hilos = 2
lista = [motor + "/bin/qemu-system-x86_64", "-L", motor + "/share/qemu", "-nodefaults", "-no-user-config", "-machine", maquina, "-accel", "kvm", "-cpu", cpu,
  "-smp", f"cpus={hilos},sockets=1,cores={hilos},threads=1", "-m", "8192M", "-rtc", rtc, "-global", "ICH9-LPC.disable_s3=1", "-global", "ICH9-LPC.disable_s4=1",
  "-qmp", f"unix:{d}/qmp,server=on,wait=off", "-gdb", f"unix:{d}/gdb,server=on,wait=off", "-display", "none",
  "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={motor}/firmware/ovmf-codigo-windows11.fd", "-drive", f"if=pflash,format=raw,unit=1,file={d}/vars.fd",
  "-drive", f"if=none,id=disco,format=qcow2,{disco}file={d}/disco.qcow2", "-device", tarjeta[0],
  "-drive", f"if=none,id=iso,format=raw,media=cdrom,readonly=on,file={iso}", "-device", "ide-cd,id=lector,drive=iso,bus=ide.0,bootindex=2",
  "-drive", f"if=none,id=resp,format=raw,media=cdrom,readonly=on,file={d}/respuestas.iso", "-device", "ide-cd,drive=resp,bus=ide.1",
  "-netdev", "user,id=red", "-device", "e1000e,netdev=red,romfile=", "-device", "virtio-vga,xres=1920,yres=1080,max_outputs=1",
  "-chardev", f"socket,id=chrtpm,path={d}/tpm.sock", "-tpmdev", "emulator,id=tpm0,chardev=chrtpm", "-device", "tpm-tis,tpmdev=tpm0"]
lista += ["-device", "qemu-xhci,id=usb", "-device", "usb-tablet,bus=usb.0"] if usb else []
lista += ["-object", "rng-builtin,id=azar", "-device", "virtio-rng-pci,rng=azar", "-device", "virtio-balloon-pci,id=globo,free-page-reporting=on,deflate-on-oom=on",
  "-device", "virtio-serial-pci,id=serie", "-chardev", "qemu-vdagent,id=agente,name=vdagent,clipboard=on,mouse=off", "-device", "virtserialport,bus=serie.0,chardev=agente,name=com.redhat.spice.0"] if virtio else []
qemu = subprocess.Popen(lista, env=env, stderr=open(d + "/error.log", "w"))
for _ in range(100):
    try: s = socket.socket(socket.AF_UNIX); s.connect(d + "/qmp"); break
    except OSError: time.sleep(0.1)
f = s.makefile("rw"); f.readline()
def qmp(que, **datos):
    f.write(json.dumps({"execute": que, "arguments": datos}) + "\n"); f.flush()
    while True:
        r = json.loads(f.readline())
        if "event" in r:
            if r["event"] not in ("RTC_CHANGE", "NIC_RX_FILTER_CHANGED"): decir("evento", r["event"], json.dumps(r.get("data", {}))[:150])
            continue
        return r.get("return", r)
qmp("qmp_capabilities")
for _ in range(24): qmp("send-key", keys=[{"type": "qcode", "data": "spc"}]); time.sleep(0.7)

def hilos_cpu():
    t = {}
    for x in glob.glob(f"/proc/{qemu.pid}/task/*/stat"):
        try: c = open(x).read()
        except OSError: continue
        n = c[c.index("(") + 1:c.rindex(")")]; p = c[c.rindex(")") + 2:].split(); t[n] = t.get(n, 0) + int(p[11]) + int(p[12])
    return t
def foto():
    qmp("screendump", filename=d + "/p.ppm"); time.sleep(0.3); return Image.open(d + "/p.ppm").convert("RGB")
def mostrar(im):
    im = im.copy(); im.thumbnail((480, 300)); b = io.BytesIO(); im.save(b, "JPEG", quality=45); print("FOTO", base64.b64encode(b.getvalue()).decode(), flush=True)
ultima, quieta, antes, escritos, im = "", time.time(), hilos_cpu(), 0, None
try:
    while qemu.poll() is None and time.time() - inicio < 3000:
        time.sleep(20)
        if qemu.poll() is not None: break
        im = foto(); h = hashlib.sha1(im.tobytes()).hexdigest()[:6]
        disco_ = next(x["stats"] for x in qmp("query-blockstats") if x.get("device") == "disco" or "ide.2" in x.get("qdev", "") or "disco" in str(x.get("device")))
        ahora = hilos_cpu(); uso = " ".join(f"{(ahora[k] - antes.get(k, 0)) / 20:.0f}%" for k in sorted(ahora) if k.startswith("CPU "))
        if h != ultima or disco_["wr_bytes"] != escritos: quieta = time.time()
        decir(h, "escritos", disco_["wr_bytes"] >> 20, "MB · procesadores", uso); ultima, antes, escritos = h, ahora, disco_["wr_bytes"]
        if time.time() - quieta > 240:
            decir("SE CONGELÓ"); mostrar(im)
            def cuentas(): return {os.path.basename(x): int(subprocess.run(["sudo", "cat", x], capture_output=True, text=True).stdout or 0) for x in subprocess.run(f"sudo find /sys/kernel/debug/kvm -path '*{qemu.pid}-*' -maxdepth 2 -type f", shell=True, capture_output=True, text=True).stdout.split()}
            a = cuentas(); time.sleep(5); b = cuentas(); decir("KVM en 5 s:", {k: b[k] - a.get(k, 0) for k in b if b[k] != a.get(k, 0)})
            decir(qmp("query-status"), json.dumps(disco_)[:900])
            for _ in range(2):
                print(subprocess.run(["gdb", "-batch", "-nx", "-ex", f"target remote {d}/gdb", "-ex", "thread apply all info registers rip rsp eflags cs", "-ex", "detach"], capture_output=True, text=True).stdout[-2500:]); time.sleep(2)
            print(open(d + "/error.log").read()[-1500:]); qemu.kill(); raise SystemExit(1)
except (json.JSONDecodeError, BrokenPipeError, ConnectionResetError): pass
if qemu.poll() is None: decir("SE ACABÓ EL TIEMPO"); mostrar(im); qemu.kill(); raise SystemExit(1)
decir("QEMU cerró con", qemu.wait()); print(open(d + "/error.log").read()[-1500:]); mostrar(im)
decir("LLEGÓ AL ESCRITORIO Y SE APAGÓ" if qemu.returncode == 0 else "TERMINÓ MAL"); raise SystemExit(qemu.returncode)

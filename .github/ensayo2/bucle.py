"""Temporal: enciende el instalador muchas veces (sin la app) hasta que se atore, en Linux con KVM o en Windows."""
import json, os, re, shutil, socket, subprocess, sys, time
motor, iso, minutos = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]), float(sys.argv[3])
win = os.name == "nt"; sys.stdout.reconfigure(encoding="utf8", errors="replace")
d = os.path.join(os.environ["RUNNER_TEMP"], "b"); os.makedirs(d, exist_ok=True)
subprocess.run(["7z", "e", "-y", f"-o{d}", iso, "images/pxeboot/vmlinuz", "images/pxeboot/initrd.img"], check=True, stdout=subprocess.DEVNULL)
env = {**os.environ, "QEMU_MODULE_DIR": motor + "/lib/qemu"}
programa, datos, acel = (motor + "/qemu-system-x86_64.exe", motor + "/datos", "whpx") if win else (motor + "/bin/qemu-system-x86_64", motor + "/share/qemu", "kvm")
fin, bien, mal, tiempos = time.time() + minutos * 60, 0, 0, []
while time.time() < fin:
    shutil.copy(motor + "/firmware/ovmf-linux-variables.fd", d + "/vars.fd"); serie = d + "/serie.log"
    if os.path.exists(serie): os.remove(serie)
    q = subprocess.Popen([programa, "-L", datos, "-nodefaults", "-no-user-config", "-machine", "q35,smm=off,hpet=off,vmport=off", "-accel", acel, "-cpu", "host", "-smp", "cpus=4,sockets=1,cores=4,threads=1",
      "-m", "6144M", "-display", "none", "-qmp", "tcp:127.0.0.1:4455,server=on,wait=off", "-serial", "file:" + serie,
      "-drive", f"if=pflash,format=raw,unit=0,readonly=on,file={motor}/firmware/ovmf-linux-codigo.fd", "-drive", f"if=pflash,format=raw,unit=1,file={d}/vars.fd",
      "-kernel", d + "/vmlinuz", "-initrd", d + "/initrd.img", "-append", "inst.stage2=hd:LABEL=Andromeda-45-x86_64 console=ttyS0 console=tty0 ignore_loglevel printk.time=1 sysrq_always_enabled=1",
      "-drive", f"if=none,id=iso,format=raw,media=cdrom,readonly=on,file={iso}", "-device", "ide-cd,drive=iso,bus=ide.0", "-netdev", "user,id=red", "-device", "virtio-net-pci,netdev=red,romfile=", "-device", "virtio-vga",
      "-device", "qemu-xhci,id=usb", "-device", "usb-tablet,bus=usb.0", "-object", "rng-builtin,id=azar", "-device", "virtio-rng-pci,rng=azar", "-device", "virtio-balloon-pci,id=globo"], env=env, stderr=open(d + "/error.log", "w"))
    leer = lambda: re.sub(r"\x1b\[[0-9;?]*[ -/]*[@-~]|\r", "", open(serie, "rb").read().decode("utf8", "replace")) if os.path.exists(serie) else ""
    t, largo, cambio, paso = time.time(), 0, time.time(), False
    while q.poll() is None:
        time.sleep(0.5); x = leer(); i = x.find("Successfully loaded SELinux policy")
        if i >= 0 and re.search(r"systemd\[1\]: (systemd \d+|Detected|Hostname|Queued)|zram0|i801_smbus", x[i:]): paso = True; break
        if len(x) != largo: largo, cambio = len(x), time.time()
        if time.time() - cambio > (60 if win else 40) or "end Kernel panic" in x: break
    if paso: bien += 1; tiempos.append(time.time() - t)
    else:
        mal += 1; x = leer(); print(f"\n######## vuelta {bien + mal}: SE ATORÓ a los {time.time() - t:.0f} s\n" + "\n".join(l[:200] for l in x.split("\n")[-9:]), flush=True)
        s = socket.create_connection(("127.0.0.1", 4455)); f = s.makefile("rw"); f.readline()
        def qmp(que, **a):
            f.write(json.dumps({"execute": que, "arguments": a}) + "\n"); f.flush()
            while "event" in (r := json.loads(f.readline())): pass
        qmp("qmp_capabilities")
        for tecla, espera in (("w", 5), ("q", 8), ("t", 60)):
            qmp("send-key", keys=[{"type": "qcode", "data": k} for k in ("alt", "sysrq", tecla)]); time.sleep(espera)
        y = leer()[len(x):]; tareas = re.findall(r"task:(\S+)\s+state:(\S)[^\n]*pid:(\d+)", y)
        m = re.search(r"task:\S+\s+state:\S[^\n]*pid:1 .*?(?=\n[^\n]*task:)", y, re.S); print(f"--- llegaron {len(y)} letras; PID 1:\n" + (m[0][:3500] if m else "no salió"))
        print("--- otros procesos:", " ".join(f"{a}({b},{c})" for a, b, c in tareas if int(c) > 200)[:3000])
        for nombre in ("plymouthd", "dracut", "systemd-udevd", "systemd-journal"):
            m = re.search(rf"task:{nombre}\S*\s+state:.*?(?=\n[^\n]*task:)", y, re.S)
            if m: print(m[0][:1600])
        sys.stdout.flush()
    q.kill(); q.wait(); time.sleep(0.5)
tiempos.sort(); print(f"\n######## TOTAL {'Windows' if win else 'KVM'}: {bien} bien, {mal} atoradas · mediana {tiempos[len(tiempos) // 2] if tiempos else 0:.0f} s · más lenta {tiempos[-1] if tiempos else 0:.0f} s")

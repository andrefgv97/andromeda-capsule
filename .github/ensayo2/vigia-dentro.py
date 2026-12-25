import glob, os, re, select, struct, subprocess, sys, threading, time
s = open("/dev/ttyS0", "w", buffering=1)
def di(x): s.write(x + "\n")
def diario():
    p = subprocess.Popen(["journalctl", "-f", "-n", "0", "-o", "short-monotonic"], stdout=subprocess.PIPE, text=True, errors="replace")
    for l in p.stdout:
        if re.search("power key|logout|shutdown|ksmserver|kwin|libinput|i8042|atkbd|powerdevil|plasma-|rcu|stall|watchdog|lockup|segfault|dumped|irq ", l, re.I): di("J " + l.strip()[:300])
threading.Thread(target=diario, daemon=True).start()
def cuentas():
    while True:
        t = open("/proc/interrupts").read(); suma = lambda n: sum(int(x) for x in (re.search(rf"^\s*{n}:((?:\s+\d+)+)", t, re.M) or [0, "0"])[1].split())
        saludo = subprocess.run(["pgrep", "-f", "ksmserver-logout-greeter"], capture_output=True, text=True).stdout.split()
        di(f"V {open('/proc/uptime').read().split()[0]} irq1={suma(1)} irq9={suma(9)} dialogo={len(saludo)} carga={os.getloadavg()[0]}"); time.sleep(0.4)
threading.Thread(target=cuentas, daemon=True).start()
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

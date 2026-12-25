"""Temporal: vigila el QEMU de la app y, si deja de escribir en su disco, cuenta en qué está cada hilo."""
import glob, os, re, subprocess, sys, time
inicio = time.time()
def decir(*x): print(f"[vigía {int(time.time() - inicio):5d} s]", *x, flush=True)
def corre(o): return subprocess.run(o, shell=True, capture_output=True, text=True).stdout
def pid():
    x = corre("pgrep -f '^/opt/Andromeda Capsule/resources/motor/bin/qemu-system-x86_64.*Windows'").split()
    return int(x[-1]) if x else None
def hilos(p):
    t = {}
    for x in glob.glob(f"/proc/{p}/task/*/stat"):
        try: c = open(x).read()
        except OSError: continue
        n = c[c.index("(") + 1:c.rindex(")")]; q = c[c.rindex(")") + 2:].split(); t[n + ":" + x.split("/")[4]] = int(q[11]) + int(q[12])
    return t
antes, escrito, quieto, contado, viejo = {}, -1, time.time(), 0, None
while time.time() - inicio < 3300:
    time.sleep(20); p = pid()
    if not p: continue
    if p != viejo: viejo, antes, escrito, quieto, contado = p, {}, -1, time.time(), 0
    try: h = hilos(p); w = int(re.search(r"\nwrite_bytes: (\d+)", corre(f"sudo cat /proc/{p}/io"))[1])
    except TypeError: continue
    uso = " ".join(f"{k.split(':')[0].replace('qemu-system-x86', 'principal').replace('/KVM', '')}={(h[k] - antes.get(k, 0)) / 20:.0f}%" for k in sorted(h) if h[k] - antes.get(k, 0) > 10)
    if w != escrito: quieto = time.time()
    decir(f"{w >> 20} MB", uso); antes, escrito = h, w
    if time.time() - quieto > 150 and contado < 2:
        contado += 1; quieto = time.time(); decir("SE CONGELÓ")
        print(corre(f"for t in /proc/{p}/task/*; do echo \"$(cat $t/comm) $(cut -d' ' -f3 $t/stat | head -c 200) $(sudo cat $t/wchan) $(sudo cat $t/syscall | cut -c1-60)\"; done"))
        print(corre(f"sudo gdb -p {p} -batch -nx -ex 'thread apply all bt 14' 2>/dev/null")[-9000:])
        a = {x: corre(f"sudo cat {x}") for x in corre(f"sudo find /sys/kernel/debug/kvm -path '*{p}-*' -maxdepth 2 -type f").split()}; time.sleep(5)
        print("KVM en 5 s:", {os.path.basename(x): int(corre(f"sudo cat {x}") or 0) - int(a[x] or 0) for x in a if corre(f"sudo cat {x}") != a[x]}, flush=True)

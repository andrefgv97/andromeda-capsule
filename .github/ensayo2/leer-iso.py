"""Saca archivos sueltos de la ISO de Andromeda Linux publicada en partes, sin bajarla entera."""
import json, struct, subprocess, sys, urllib.request
BASE = "https://github.com/andrefgv97/andromeda-linux/releases/download/v0.3/"
def pedir(url, a=None, b=None):
    cab = ["-H", f"Range: bytes={a}-{b}"] if a is not None else []
    return subprocess.run(["curl", "-sSL", "--retry", "4", *cab, url], check=True, capture_output=True).stdout
m = json.loads(pedir(BASE + "andromeda-linux-0.3-x86_64.json")); partes, x = [], 0
for p in m["partes"]: partes.append((x, p["tamano"], p["archivo"])); x += p["tamano"]
print([(a, t, n) for a, t, n in partes], file=sys.stderr)
def leer(desde, cuanto):
    r = b""
    for a, t, n in partes:
        i, f = max(desde, a), min(desde + cuanto, a + t)
        if i < f: r += pedir(BASE + n, i - a, f - a - 1)
    assert len(r) == cuanto, (len(r), cuanto); return r
pvd = leer(16 * 2048, 2048); raiz = pvd[156:190]
def lista(lba, largo):
    d, i = leer(lba * 2048, largo), 0
    while i < largo:
        n = d[i]
        if n == 0: i = (i // 2048 + 1) * 2048; continue
        r = d[i:i + n]; nombre = r[33:33 + r[32]].decode("latin1").split(";")[0].lower(); su = r[33 + r[32] + (1 - r[32] % 2):]
        # Rock Ridge: el nombre de verdad
        k = 0; largo_real = ""
        while k + 4 <= len(su) and su[k + 2] >= 4:
            if su[k:k + 2] == b"NM": largo_real += su[k + 5:k + su[k + 2]].decode()
            k += su[k + 2]
        yield largo_real or nombre, struct.unpack("<I", r[2:6])[0], struct.unpack("<I", r[10:14])[0], bool(r[25] & 2)
        i += n
def buscar(ruta):
    lba, largo = struct.unpack("<I", raiz[2:6])[0], struct.unpack("<I", raiz[10:14])[0]
    for p in ruta.split("/"):
        for n, l, t, dir in lista(lba, largo):
            if n == p: lba, largo = l, t; break
        else: raise SystemExit(f"no está {p}")
    return lba, largo
import os
for ruta in sys.argv[2:]:
    lba, largo = buscar(ruta); print(ruta, largo, file=sys.stderr); open(os.path.join(sys.argv[1], ruta.split("/")[-1]), "wb").write(leer(lba * 2048, largo))

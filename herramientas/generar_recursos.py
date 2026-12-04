"""Genera el ícono (AppIcon.icns) y los sonidos (tonos Quindar y clic de palanca) de Andromeda Capsule.

Uso:  python3 herramientas/generar_recursos.py
Necesita Pillow y numpy. La letra del parche es Anton (licencia OFL).
"""
import math
import struct
import sys
import wave
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

RAIZ = Path(__file__).resolve().parent.parent
RECURSOS = RAIZ / "Recursos"
ESCALA = 2                      # se dibuja al doble y se reduce, para bordes suaves
LADO = 1024 * ESCALA
FUENTE = "/usr/share/fonts/truetype/google-fonts/ofl/anton/Anton-Regular.ttf"


def s(valor):
    """Convierte medidas del lienzo de 1024 al lienzo grande."""
    return int(round(valor * ESCALA))


def hex_rgb(h, a=255):
    return ((h >> 16) & 255, (h >> 8) & 255, h & 255, a)


def degradado(tamano, arriba, abajo, horizontal=False):
    """Imagen RGBA con un degradado lineal entre dos colores."""
    ancho, alto = tamano
    if horizontal:
        t = np.linspace(0, 1, ancho)[None, :].repeat(alto, 0)
    else:
        t = np.linspace(0, 1, alto)[:, None].repeat(ancho, 1)
    a = np.array(arriba, dtype=float)
    b = np.array(abajo, dtype=float)
    pix = a[None, None, :] * (1 - t[..., None]) + b[None, None, :] * t[..., None]
    return Image.fromarray(pix.astype(np.uint8), "RGBA")


def radial(tamano, centro, radio, dentro, fuera):
    ancho, alto = tamano
    y, x = np.mgrid[0:alto, 0:ancho]
    d = np.clip(np.hypot(x - centro[0], y - centro[1]) / radio, 0, 1)
    a = np.array(dentro, dtype=float)
    b = np.array(fuera, dtype=float)
    pix = a[None, None, :] * (1 - d[..., None]) + b[None, None, :] * d[..., None]
    return Image.fromarray(pix.astype(np.uint8), "RGBA")


def ruido(tamano, sigma=40, semilla=1, estirar=1):
    rng = np.random.default_rng(semilla)
    ancho, alto = tamano
    base = rng.normal(128, sigma, (alto, max(1, ancho // estirar))).clip(0, 255).astype(np.uint8)
    img = Image.fromarray(base, "L")
    if estirar > 1:
        img = img.resize((ancho, alto), Image.BILINEAR)
    return img


def mezclar_grano(capa, mascara, intensidad, semilla, estirar=1):
    """Oscurece y aclara la capa con ruido, solo dentro de la máscara."""
    grano = ruido(capa.size, semilla=semilla, estirar=estirar)
    claro = Image.new("RGBA", capa.size, (255, 255, 255, 0))
    oscuro = Image.new("RGBA", capa.size, (0, 0, 0, 0))
    g = np.asarray(grano, dtype=float)
    alfa_claro = ((g - 128).clip(0, None) / 127 * 255 * intensidad).astype(np.uint8)
    alfa_oscuro = ((128 - g).clip(0, None) / 128 * 255 * intensidad).astype(np.uint8)
    m = np.asarray(mascara, dtype=float) / 255
    claro.putalpha(Image.fromarray((alfa_claro * m).astype(np.uint8)))
    oscuro.putalpha(Image.fromarray((alfa_oscuro * m).astype(np.uint8)))
    capa.alpha_composite(claro)
    capa.alpha_composite(oscuro)


def mascara_squircle(tamano, caja, radio):
    m = Image.new("L", tamano, 0)
    ImageDraw.Draw(m).rounded_rectangle(caja, radius=radio, fill=255)
    return m


def tornillo(lienzo, cx, cy, r, angulo):
    capa = radial((r * 2, r * 2), (r * 0.7, r * 0.6), r * 1.3, hex_rgb(0xEEF0F1), hex_rgb(0x4C5357))
    m = Image.new("L", (r * 2, r * 2), 0)
    ImageDraw.Draw(m).ellipse((0, 0, r * 2 - 1, r * 2 - 1), fill=255)
    sombra = Image.new("RGBA", lienzo.size, (0, 0, 0, 0))
    ImageDraw.Draw(sombra).ellipse((cx - r, cy - r + s(3), cx + r, cy + r + s(3)), fill=(0, 0, 0, 120))
    lienzo.alpha_composite(sombra.filter(ImageFilter.GaussianBlur(s(3))))
    lienzo.paste(capa, (cx - r, cy - r), m)
    d = ImageDraw.Draw(lienzo)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=(0, 0, 0, 140), width=s(2))
    dx = math.cos(angulo) * r * 0.72
    dy = math.sin(angulo) * r * 0.72
    d.line((cx - dx, cy - dy, cx + dx, cy + dy), fill=(30, 33, 35, 230), width=s(5))


def texto_en_arco(lienzo, texto, centro, radio, tamano, color, arriba=True):
    """Bordado sobre la banda: cada letra va derecha respecto al centro del parche."""
    fuente = ImageFont.truetype(FUENTE, tamano)
    anchos = [fuente.getlength(c) for c in texto]
    espacio = tamano * 0.10
    total = sum(anchos) + espacio * (len(texto) - 1)
    angulo_total = total / radio
    actual = -angulo_total / 2
    for c, ancho in zip(texto, anchos):
        centro_letra = actual + (ancho / 2) / radio
        caja = int(tamano * 1.6)
        letra = Image.new("RGBA", (caja, caja), (0, 0, 0, 0))
        dl = ImageDraw.Draw(letra)
        dl.text((caja / 2, caja / 2), c, font=fuente, fill=color, anchor="mm",
                stroke_width=max(1, tamano // 28), stroke_fill=(20, 26, 40, 200))
        grados = math.degrees(centro_letra)
        if arriba:
            x = centro[0] + radio * math.sin(centro_letra)
            y = centro[1] - radio * math.cos(centro_letra)
            girada = letra.rotate(-grados, resample=Image.BICUBIC)
        else:
            x = centro[0] + radio * math.sin(centro_letra)
            y = centro[1] + radio * math.cos(centro_letra)
            girada = letra.rotate(grados, resample=Image.BICUBIC)
        lienzo.alpha_composite(girada, (int(x - caja / 2), int(y - caja / 2)))
        actual += (ancho + espacio) / radio


def capsula(tam):
    """Módulo de mando: cono metálico, escudo térmico de bronce, ventanilla y sonda. Las piezas se enciman."""
    capa = Image.new("RGBA", (tam, tam), (0, 0, 0, 0))

    def p(x, y):
        return (x * tam, y * tam)

    # Sonda de acoplamiento, metida en la punta del cono.
    d = ImageDraw.Draw(capa)
    d.rectangle((*p(0.475, 0.07), *p(0.525, 0.175)), fill=hex_rgb(0x9AA3A8))
    d.ellipse((*p(0.468, 0.04), *p(0.532, 0.104)), fill=hex_rgb(0xDCE0E2))

    cono = [p(0.42, 0.16), p(0.58, 0.16), p(0.88, 0.70), p(0.12, 0.70)]
    m = Image.new("L", (tam, tam), 0)
    ImageDraw.Draw(m).polygon(cono, fill=255)
    metal = degradado((tam, tam), hex_rgb(0xF6F8F9), hex_rgb(0x4F5860), horizontal=True)
    capa.paste(metal, (0, 0), m)
    mezclar_grano(capa, m, 0.18, semilla=7, estirar=1)

    d = ImageDraw.Draw(capa)
    for y in (0.36, 0.55):
        izq = 0.42 - 0.30 * (y - 0.16) / 0.54
        der = 0.58 + 0.30 * (y - 0.16) / 0.54
        d.line((*p(izq + 0.01, y), *p(der - 0.01, y)), fill=(0, 0, 0, 70), width=max(2, tam // 160))

    ventana = [p(0.31, 0.44), p(0.41, 0.42), p(0.42, 0.51), p(0.31, 0.53)]
    mv = Image.new("L", (tam, tam), 0)
    ImageDraw.Draw(mv).polygon(ventana, fill=255)
    vidrio = degradado((tam, tam), hex_rgb(0x7CC8F0), hex_rgb(0x0B2440))
    capa.paste(vidrio, (0, 0), mv)
    d.line((*p(0.325, 0.452), *p(0.36, 0.445)), fill=(255, 255, 255, 170), width=max(2, tam // 120))

    der47 = 0.58 + 0.30 * (0.47 - 0.16) / 0.54
    d.rectangle((*p(der47 - 0.075, 0.465), *p(der47 - 0.035, 0.515)), fill=hex_rgb(0x3E464C))

    # Escudo térmico: comparte el borde inferior del cono.
    curva = [p(0.12, 0.70)]
    for i in range(1, 41):
        t = i / 40
        x = (1 - t) ** 2 * 0.12 + 2 * (1 - t) * t * 0.5 + t ** 2 * 0.88
        y = (1 - t) ** 2 * 0.70 + 2 * (1 - t) * t * 0.90 + t ** 2 * 0.70
        curva.append(p(x, y))
    me = Image.new("L", (tam, tam), 0)
    ImageDraw.Draw(me).polygon(curva, fill=255)
    bronce = degradado((tam, tam), hex_rgb(0xDDA35C), hex_rgb(0x5E3A1C))
    capa.paste(bronce, (0, 0), me)
    mezclar_grano(capa, me, 0.30, semilla=9)

    d = ImageDraw.Draw(capa)
    d.polygon(cono, outline=(0, 0, 0, 110), width=max(2, tam // 130))
    d.line(curva, fill=(0, 0, 0, 110), width=max(2, tam // 130))
    return capa


def galaxia(lienzo, centro, radio, giro):
    """La galaxia de Andrómeda bordada en el campo: núcleo brillante y brazos de puntadas."""
    capa = Image.new("RGBA", lienzo.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(capa)
    cx, cy = centro
    d.ellipse((cx - radio, cy - radio * 0.42, cx + radio, cy + radio * 0.42), fill=(170, 150, 255, 70))
    capa = capa.filter(ImageFilter.GaussianBlur(radio * 0.25))
    d = ImageDraw.Draw(capa)
    rng = np.random.default_rng(3)
    for brazo in range(2):
        for i in range(120):
            t = i / 120
            ang = brazo * math.pi + t * 3.4 * math.pi
            r = radio * (0.12 + 0.88 * t)
            x = r * math.cos(ang) + rng.normal(0, radio * 0.03)
            y = r * math.sin(ang) * 0.42 + rng.normal(0, radio * 0.02)
            xr = cx + x * math.cos(giro) - y * math.sin(giro)
            yr = cy + x * math.sin(giro) + y * math.cos(giro)
            pr = max(1, int(radio * 0.025 * (1.2 - t)))
            d.ellipse((xr - pr, yr - pr, xr + pr, yr + pr), fill=(235, 228, 255, int(200 * (1 - t * 0.6))))
    d.ellipse((cx - radio * 0.12, cy - radio * 0.08, cx + radio * 0.12, cy + radio * 0.08), fill=(255, 248, 230, 255))
    lienzo.alpha_composite(capa)


def icono():
    lienzo = Image.new("RGBA", (LADO, LADO), (0, 0, 0, 0))
    caja = (s(100), s(100), s(924), s(924))
    radio = s(186)

    # Sombra de la placa.
    sombra = Image.new("RGBA", lienzo.size, (0, 0, 0, 0))
    ImageDraw.Draw(sombra).rounded_rectangle((caja[0], caja[1] + s(14), caja[2], caja[3] + s(14)), radius=radio, fill=(0, 0, 0, 120))
    lienzo.alpha_composite(sombra.filter(ImageFilter.GaussianBlur(s(18))))

    # Placa de consola: pintura gris verdoso, cepillado horizontal y grano.
    mascara = mascara_squircle(lienzo.size, caja, radio)
    placa = degradado(lienzo.size, hex_rgb(0x52615B), hex_rgb(0x2A3431))
    lienzo.paste(placa, (0, 0), mascara)
    mezclar_grano(lienzo, mascara, 0.10, semilla=2, estirar=40)
    mezclar_grano(lienzo, mascara, 0.08, semilla=3)

    # Bisel: luz arriba, sombra abajo.
    bisel = Image.new("RGBA", lienzo.size, (0, 0, 0, 0))
    db = ImageDraw.Draw(bisel)
    db.rounded_rectangle(caja, radius=radio, outline=(255, 255, 255, 70), width=s(5))
    luz = degradado(lienzo.size, (255, 255, 255, 255), (0, 0, 0, 255))
    alfa = np.asarray(bisel.split()[3], dtype=float) / 255
    luz_np = np.asarray(luz, dtype=float)
    salida = luz_np.copy()
    salida[..., 3] = alfa * 120
    lienzo.alpha_composite(Image.fromarray(salida.astype(np.uint8), "RGBA"))

    # Tornillos en las esquinas.
    for (x, y, a) in [(190, 190, 0.6), (834, 190, 2.1), (190, 834, 1.2), (834, 834, 0.2)]:
        tornillo(lienzo, s(x), s(y), s(26), a)

    # Parche bordado.
    c = (LADO // 2, LADO // 2)
    r_ext = s(318)
    sombra = Image.new("RGBA", lienzo.size, (0, 0, 0, 0))
    ImageDraw.Draw(sombra).ellipse((c[0] - r_ext, c[1] - r_ext + s(12), c[0] + r_ext, c[1] + r_ext + s(12)), fill=(0, 0, 0, 150))
    lienzo.alpha_composite(sombra.filter(ImageFilter.GaussianBlur(s(14))))

    parche = Image.new("RGBA", lienzo.size, (0, 0, 0, 0))
    dp = ImageDraw.Draw(parche)
    # Borde de hilo dorado con puntadas de sobrehilado.
    dp.ellipse((c[0] - r_ext, c[1] - r_ext, c[0] + r_ext, c[1] + r_ext), fill=hex_rgb(0xD9A441))
    for i in range(720):
        ang = i / 720 * 2 * math.pi
        inc = 0.05
        x1 = c[0] + (r_ext - s(4)) * math.cos(ang)
        y1 = c[1] + (r_ext - s(4)) * math.sin(ang)
        x2 = c[0] + (r_ext - s(36)) * math.cos(ang + inc)
        y2 = c[1] + (r_ext - s(36)) * math.sin(ang + inc)
        tono = (255, 226, 140, 150) if i % 2 == 0 else (150, 104, 30, 120)
        dp.line((x1, y1, x2, y2), fill=tono, width=s(2))

    # Banda azul marino con puntada satinada.
    r_banda = s(282)
    dp.ellipse((c[0] - r_banda, c[1] - r_banda, c[0] + r_banda, c[1] + r_banda), fill=hex_rgb(0x1F3A68))
    banda_m = Image.new("L", lienzo.size, 0)
    ImageDraw.Draw(banda_m).ellipse((c[0] - r_banda, c[1] - r_banda, c[0] + r_banda, c[1] + r_banda), fill=255)
    mezclar_grano(parche, banda_m, 0.22, semilla=5, estirar=6)

    texto_en_arco(parche, "ANDROMEDA", c, s(240), s(58), hex_rgb(0xF2EAD3), arriba=True)
    texto_en_arco(parche, "CAPSULE", c, s(240), s(58), hex_rgb(0xF2EAD3), arriba=False)
    dp = ImageDraw.Draw(parche)
    for i in range(2):
        ang = math.pi + i * math.pi
        x = c[0] + s(240) * math.cos(ang)
        y = c[1] + s(240) * math.sin(ang)
        dp.ellipse((x - s(9), y - s(9), x + s(9), y + s(9)), fill=hex_rgb(0xFFB23E))

    # Campo del espacio.
    r_campo = s(196)
    campo = radial(lienzo.size, (c[0] - s(60), c[1] - s(70)), r_campo * 1.6, hex_rgb(0x1B2D57), hex_rgb(0x04070F))
    campo_m = Image.new("L", lienzo.size, 0)
    ImageDraw.Draw(campo_m).ellipse((c[0] - r_campo, c[1] - r_campo, c[0] + r_campo, c[1] + r_campo), fill=255)
    parche.paste(campo, (0, 0), campo_m)
    mezclar_grano(parche, campo_m, 0.12, semilla=8, estirar=3)
    dp = ImageDraw.Draw(parche)
    dp.ellipse((c[0] - r_campo, c[1] - r_campo, c[0] + r_campo, c[1] + r_campo), outline=hex_rgb(0xF2EAD3), width=s(7))

    galaxia(parche, (c[0] - s(88), c[1] - s(92)), s(62), -0.5)

    rng = np.random.default_rng(12)
    dp = ImageDraw.Draw(parche)
    for _ in range(26):
        ang = rng.uniform(0, 2 * math.pi)
        dist = math.sqrt(rng.uniform(0.05, 0.85)) * r_campo
        x = c[0] + dist * math.cos(ang)
        y = c[1] + dist * math.sin(ang)
        rr = rng.uniform(2.0, 4.2) * ESCALA
        dp.ellipse((x - rr, y - rr, x + rr, y + rr), fill=(242, 234, 211, 235))
    for (x, y, t) in [(c[0] + s(110), c[1] - s(120), s(16)), (c[0] - s(130), c[1] + s(80), s(12))]:
        dp.line((x - t, y, x + t, y), fill=(242, 234, 211, 255), width=s(3))
        dp.line((x, y - t, x, y + t), fill=(242, 234, 211, 255), width=s(3))

    # Órbita de hilo: la mitad trasera va antes de la cápsula y la delantera después.
    orbita_caja = (c[0] - s(178), c[1] - s(60), c[0] + s(178), c[1] + s(60))

    def orbita(mitad):
        capa = Image.new("RGBA", lienzo.size, (0, 0, 0, 0))
        do = ImageDraw.Draw(capa)
        inicio, fin = (180, 360) if mitad == "atras" else (0, 180)
        do.arc(orbita_caja, inicio, fin, fill=hex_rgb(0xF2EAD3), width=s(6))
        return capa.rotate(18, center=c, resample=Image.BICUBIC)

    parche.alpha_composite(orbita("atras"))
    nave = capsula(s(250)).rotate(-28, resample=Image.BICUBIC, expand=False)
    sombra_nave = Image.new("RGBA", nave.size, (0, 0, 0, 0))
    sombra_nave.putalpha(nave.split()[3].point(lambda v: int(v * 0.5)))
    parche.alpha_composite(sombra_nave.filter(ImageFilter.GaussianBlur(s(6))), (c[0] - s(125) + s(6), c[1] - s(140) + s(10)))
    parche.alpha_composite(nave, (c[0] - s(125), c[1] - s(140)))
    parche.alpha_composite(orbita("delante"))

    # Recorte circular del parche y textura de tela encima.
    parche_m = Image.new("L", lienzo.size, 0)
    ImageDraw.Draw(parche_m).ellipse((c[0] - r_ext, c[1] - r_ext, c[0] + r_ext, c[1] + r_ext), fill=255)
    recortado = Image.new("RGBA", lienzo.size, (0, 0, 0, 0))
    recortado.paste(parche, (0, 0), parche_m)
    mezclar_grano(recortado, parche_m, 0.10, semilla=21)
    lienzo.alpha_composite(recortado)

    final = lienzo.resize((1024, 1024), Image.LANCZOS)
    final.save(RAIZ / "herramientas" / "icono-1024.png")
    tamanos = [(16, 16), (32, 32), (64, 64), (128, 128), (256, 256), (512, 512), (1024, 1024)]
    final.save(RECURSOS / "AppIcon.icns", sizes=tamanos)
    print("Ícono listo:", RECURSOS / "AppIcon.icns")


def escribir_wav(nombre, muestras, frecuencia=44100):
    ruta = RECURSOS / nombre
    with wave.open(str(ruta), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(frecuencia)
        datos = b"".join(struct.pack("<h", int(max(-1, min(1, m)) * 32767)) for m in muestras)
        w.writeframes(datos)
    print("Sonido listo:", ruta)


def tono_quindar(hz, duracion=0.25, volumen=0.32, frecuencia=44100):
    """Tono Quindar: seno puro de 250 ms con entrada y salida suaves para que no truene."""
    n = int(duracion * frecuencia)
    rampa = int(0.006 * frecuencia)
    muestras = []
    for i in range(n):
        env = 1.0
        if i < rampa:
            env = 0.5 - 0.5 * math.cos(math.pi * i / rampa)
        elif i > n - rampa:
            env = 0.5 - 0.5 * math.cos(math.pi * (n - i) / rampa)
        muestras.append(volumen * env * math.sin(2 * math.pi * hz * i / frecuencia))
    return muestras


def clic_palanca(frecuencia=44100):
    """Clac de un interruptor de palanca: golpe de ruido, chasquido metálico y un golpe grave corto."""
    rng = np.random.default_rng(4)
    n = int(0.06 * frecuencia)
    muestras = []
    for i in range(n):
        t = i / frecuencia
        golpe = 0.55 * rng.normal(0, 0.5) * math.exp(-t / 0.0016)
        chasquido = 0.35 * math.sin(2 * math.pi * 1900 * t) * math.exp(-t / 0.004)
        grave = 0.45 * math.sin(2 * math.pi * 150 * t) * math.exp(-t / 0.012)
        muestras.append(0.8 * (golpe + chasquido + grave))
    return muestras


if __name__ == "__main__":
    RECURSOS.mkdir(exist_ok=True)
    if "--sin-icono" not in sys.argv:
        icono()
    escribir_wav("quindar-inicio.wav", tono_quindar(2525))
    escribir_wav("quindar-fin.wav", tono_quindar(2475))
    escribir_wav("palanca.wav", clic_palanca())

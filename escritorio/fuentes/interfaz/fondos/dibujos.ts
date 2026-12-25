// Los siete fondos, uno por tema, con los mismos dibujos de la app para Mac. Lo que no se mueve se pinta una sola vez.
import type { TemaID } from "../../comun/tipos.ts";
import { Azar } from "../azar.ts";

type Ctx = CanvasRenderingContext2D;
type Punto = [number, number];

export interface Dibujo {
  /** Lo que se queda quieto detrás de todo. */
  base(c: Ctx, w: number, h: number): void;
  /** Lo que se mueve, con el tiempo en segundos. */
  cuadro(c: Ctx, w: number, h: number, t: number): void;
  /** Lo que se queda quieto por delante (líneas de barrido, viñeta). */
  frente?(c: Ctx, w: number, h: number): void;
}

const TAU = Math.PI * 2;

function lineal(c: Ctx, [x0, y0]: Punto, [x1, y1]: Punto, ...paradas: [number, string][]): CanvasGradient {
  const g = c.createLinearGradient(x0, y0, x1, y1);
  for (const [donde, color] of paradas) g.addColorStop(donde, color);
  return g;
}

function radial(c: Ctx, x: number, y: number, r0: number, r1: number, ...paradas: [number, string][]): CanvasGradient {
  const g = c.createRadialGradient(x, y, r0, x, y, r1);
  for (const [donde, color] of paradas) g.addColorStop(donde, color);
  return g;
}

function circulo(c: Ctx, x: number, y: number, r: number, relleno: string | CanvasGradient): void {
  c.fillStyle = relleno;
  c.beginPath();
  c.arc(x, y, r, 0, TAU);
  c.fill();
}

const estrellas = (() => {
  const a = new Azar(11);
  return Array.from({ length: 170 }, () => ({ x: a.real(), y: a.real(), radio: a.real(0.4, 1.6), fase: a.real(0, 6.283), velocidad: a.real(0.6, 2.2) }));
})();

// MARK: Sala de control: la pantalla mural de seguimiento orbital

const sala: Dibujo = {
  base(c, w, h) {
    c.fillStyle = lineal(c, [0, 0], [0, h], [0, "#081114"], [0.5, "#0b1619"], [1, "#060b0d"]);
    c.fillRect(0, 0, w, h);
    const arriba = h * 0.1;
    const abajo = h * 0.86;
    const alto = abajo - arriba;
    const centro = arriba + alto / 2;
    c.beginPath();
    for (let i = 0; i <= 12; i++) {
      c.moveTo((w * i) / 12, arriba);
      c.lineTo((w * i) / 12, abajo);
    }
    for (let i = 0; i <= 6; i++) {
      c.moveTo(0, arriba + (alto * i) / 6);
      c.lineTo(w, arriba + (alto * i) / 6);
    }
    c.strokeStyle = "rgb(46 99 87 / .35)";
    c.lineWidth = 1;
    c.stroke();
    c.beginPath();
    c.moveTo(0, centro);
    c.lineTo(w, centro);
    c.strokeStyle = "rgb(63 138 120 / .55)";
    c.lineWidth = 1.2;
    c.stroke();
    c.font = '10px "DejaVu Mono", monospace';
    c.textAlign = "center";
    c.textBaseline = "middle";
    c.fillStyle = "rgb(88 160 141 / .75)";
    ["180", "150W", "120W", "90W", "60W", "30W", "0", "30E", "60E", "90E", "120E", "150E", "180"].forEach((texto, i) => {
      c.fillText(texto, Math.min(Math.max((w * i) / 12, 18), w - 18), abajo + 12);
    });
    // Órbitas anteriores: la Tierra gira debajo y cada vuelta queda corrida al oeste.
    c.setLineDash([3, 5]);
    for (let orbita = 0; orbita < 4; orbita++) {
      c.beginPath();
      for (let x = 0; x <= w; x += 4) c.lineTo(x, centro - alto * 0.3 * Math.sin(TAU * (x / w + orbita * 0.0625)));
      c.strokeStyle = `rgb(125 242 166 / ${orbita === 0 ? 0.55 : 0.24 - orbita * 0.04})`;
      c.lineWidth = orbita === 0 ? 1.6 : 1.1;
      c.stroke();
    }
    c.setLineDash([]);
  },
  cuadro(c, w, h, t) {
    const alto = h * 0.76;
    const centro = h * 0.1 + alto / 2;
    const curva = (x: number) => centro - alto * 0.3 * Math.sin((TAU * x) / w);
    const x = ((t * 0.012) % 1) * w;
    c.beginPath();
    for (let i = Math.max(0, x - w * 0.18); i <= x; i += 3) c.lineTo(i, curva(i));
    c.strokeStyle = "rgb(159 255 196 / .85)";
    c.lineWidth = 2;
    c.stroke();
    for (const [radio, alfa] of [[16, 0.1], [8, 0.28], [3.5, 1]] as const) circulo(c, x, curva(x), radio, `rgb(184 255 211 / ${alfa})`);
    c.font = 'bold 10px "DejaVu Mono", monospace';
    c.textAlign = "left";
    c.textBaseline = "middle";
    c.fillStyle = "rgb(184 255 211 / .9)";
    c.fillText("CAP-1", x + 10, curva(x) - 12);
  },
  frente(c, w, h) {
    c.fillStyle = "rgb(0 0 0 / .18)";
    for (let y = 0; y < h; y += 3) c.fillRect(0, y, w, 1);
    c.fillStyle = radial(c, w / 2, h / 2, Math.min(w, h) * 0.35, Math.max(w, h) * 0.75, [0, "rgb(0 0 0 / 0)"], [1, "rgb(0 0 0 / .55)"]);
    c.fillRect(0, 0, w, h);
  },
};

// MARK: Nebulosa Andromeda

const nebulosa: Dibujo = {
  base(c, w, h) {
    c.fillStyle = "#0b0b1e";
    c.fillRect(0, 0, w, h);
  },
  cuadro(c, w, h, t) {
    const nubes: [string, number, number, number, number, number][] = [
      ["139 92 246", 0.42, 0.3, 0.35, 0.55, 0.031],
      ["34 211 238", 0.3, 0.72, 0.62, 0.5, 0.023],
      ["244 114 182", 0.26, 0.55, 0.2, 0.42, 0.041],
    ];
    nubes.forEach(([color, alfa, x, y, r, v], i) => {
      const cx = w * (x + 0.06 * Math.sin(t * v + i * 2.1));
      const cy = h * (y + 0.05 * Math.cos(t * v * 1.3 + i * 2.1));
      const radio = Math.max(w, h) * r;
      c.fillStyle = radial(c, cx, cy, 0, radio, [0, `rgb(${color} / ${alfa})`], [1, `rgb(${color} / 0)`]);
      c.fillRect(0, 0, w, h);
    });
    c.fillStyle = "#fff";
    for (const e of estrellas) {
      c.globalAlpha = 0.35 + 0.65 * (0.5 + 0.5 * Math.sin(t * e.velocidad + e.fase));
      c.beginPath();
      c.arc(e.x * w, e.y * h, e.radio, 0, TAU);
      c.fill();
    }
    c.globalAlpha = 1;
    // Una estrella fugaz cada nueve segundos.
    const numero = Math.floor(t / 9);
    const p = (t - numero * 9) / 0.9;
    if (p < 1) {
      const a = new Azar(numero + 77);
      const x = a.real(0.1, 0.8) * w + 420 * p;
      const y = a.real(0.05, 0.4) * h + 160 * p;
      c.strokeStyle = lineal(c, [x - 150, y - 57], [x, y], [0, "rgb(255 255 255 / 0)"], [1, `rgb(255 255 255 / ${0.9 * (1 - p)})`]);
      c.lineWidth = 1.6;
      c.beginPath();
      c.moveTo(x - 150, y - 57);
      c.lineTo(x, y);
      c.stroke();
    }
  },
};

// MARK: Lluvia de código

const glifos = [..."ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉ0123456789"];
const columnas = (() => {
  const a = new Azar(23);
  return Array.from({ length: 220 }, () => ({ velocidad: a.real(70, 190), fase: a.real(0, 2000), largo: Math.floor(a.real(7, 15)), semilla: Number(a.entero() % 997n) }));
})();
let hojaGlifos: HTMLCanvasElement | null = null;

/** Cada glifo se dibuja una vez, en verde para la estela y casi blanco para la cabeza, y luego solo se estampa. */
function prepararGlifos(): HTMLCanvasElement {
  if (hojaGlifos) return hojaGlifos;
  const hoja = document.createElement("canvas");
  hoja.width = glifos.length * 40;
  hoja.height = 80;
  const c = hoja.getContext("2d")!;
  c.scale(2, 2);
  c.textAlign = "center";
  c.textBaseline = "middle";
  glifos.forEach((g, i) => {
    c.font = '15px "DejaVu Mono", "Noto Sans Mono CJK JP", "MS Gothic", monospace';
    c.fillStyle = "#3dff7e";
    c.fillText(g, i * 20 + 10, 10);
    c.font = 'bold 15px "DejaVu Mono", "Noto Sans Mono CJK JP", "MS Gothic", monospace';
    c.fillStyle = "#e2ffea";
    c.fillText(g, i * 20 + 10, 30);
  });
  hojaGlifos = hoja;
  return hoja;
}

const codigo: Dibujo = {
  base(c, w, h) {
    c.fillStyle = "#020a04";
    c.fillRect(0, 0, w, h);
  },
  cuadro(c, w, h, t) {
    const hoja = prepararGlifos();
    const avance = Math.floor(t * 7);
    for (let i = 0; i < Math.min(Math.floor(w / 21) + 1, columnas.length); i++) {
      const col = columnas[i]!;
      const cabeza = (t * col.velocidad + col.fase) % (h + col.largo * 18 + 40);
      for (let k = 0; k < col.largo; k++) {
        const y = cabeza - k * 18;
        if (y < -18 || y > h + 18) continue;
        const g = (col.semilla + k * 7 + avance + i) % glifos.length;
        c.globalAlpha = k === 0 ? 1 : 0.85 * (1 - k / col.largo);
        c.drawImage(hoja, g * 40, k === 0 ? 40 : 0, 40, 40, i * 21 + 0.5, y - 10, 20, 20);
      }
    }
    c.globalAlpha = 1;
  },
};

// MARK: Steampunk

const engranes = [
  { x: 0.04, y: 0.12, radio: 0.16, dientes: 16, sentido: 1 },
  { x: 0.97, y: 0.88, radio: 0.2, dientes: 20, sentido: -1 },
  { x: 0.985, y: 0.3, radio: 0.08, dientes: 9, sentido: 1 },
  { x: 0.03, y: 0.82, radio: 0.09, dientes: 10, sentido: -1 },
  { x: 0.6, y: 1.02, radio: 0.12, dientes: 13, sentido: 1 },
  { x: 0.42, y: -0.03, radio: 0.1, dientes: 11, sentido: -1 },
];

function formaEngrane(dientes: number, r: number): { anillo: Path2D; centro: Path2D } {
  const anillo = new Path2D();
  const raiz = r * 0.84;
  const perfil: Punto[] = [[0, raiz], [0.12, raiz], [0.22, r], [0.48, r], [0.58, raiz]];
  for (let i = 0; i < dientes; i++) {
    for (const [a, radio] of perfil) {
      const angulo = ((i + a) * TAU) / dientes;
      anillo.lineTo(Math.cos(angulo) * radio, Math.sin(angulo) * radio);
    }
  }
  anillo.closePath();
  const hueco = r * 0.62;
  anillo.moveTo(hueco, 0);
  anillo.arc(0, 0, hueco, 0, TAU);
  const centro = new Path2D();
  centro.arc(0, 0, r * 0.2, 0, TAU);
  const rayos = dientes > 10 ? 6 : 4;
  for (let k = 0; k < rayos; k++) {
    // Cada rayo va del cubo al anillo y se encima en los dos para que las piezas se toquen.
    const rayo = new Path2D();
    rayo.rect(0, -r * 0.07, hueco + 2, r * 0.14);
    centro.addPath(rayo, new DOMMatrix().rotate((k * 360) / rayos));
  }
  return { anillo, centro };
}

const steampunk: Dibujo = {
  base(c, w, h) {
    c.fillStyle = lineal(c, [0, 0], [w * 0.4, h], [0, "#2b1c10"], [0.5, "#1c130b"], [1, "#120c07"]);
    c.fillRect(0, 0, w, h);
  },
  cuadro(c, w, h, t) {
    const lado = Math.min(w, h);
    for (const e of engranes) {
      const r = e.radio * lado;
      const { anillo, centro } = formaEngrane(e.dientes, r);
      c.save();
      c.translate(e.x * w, e.y * h);
      const laton = lineal(c, [-r, -r], [r, r], [0, "#e0b565"], [0.5, "#9a6a2c"], [1, "#5e3d17"]);
      const angulo = ((t * 1.6) / e.dientes) * e.sentido;
      // La luz se queda quieta: gira la pieza, no su brillo.
      const m = new DOMMatrix().rotate((angulo * 180) / Math.PI);
      const girado = new Path2D();
      girado.addPath(anillo, m);
      const nucleo = new Path2D();
      nucleo.addPath(centro, m);
      c.globalAlpha = 0.62;
      c.fillStyle = laton;
      c.fill(girado, "evenodd");
      c.fill(nucleo);
      c.strokeStyle = "rgb(46 29 11 / .8)";
      c.lineWidth = 1.2;
      c.stroke(girado);
      c.stroke(nucleo);
      c.restore();
    }
    for (let i = 0; i < 8; i++) {
      const periodo = 7 + (i % 3) * 2;
      const edad = ((t + i * 1.7) % periodo) / periodo;
      const x = w * (0.08 + 0.12 * i);
      const y = h * (1.05 - 0.55 * edad);
      const r = 30 + 110 * edad;
      const alfa = 0.16 * (1 - edad) * Math.min(1, edad * 6);
      circulo(c, x, y, r, radial(c, x, y, 0, r, [0, `rgb(255 246 230 / ${alfa})`], [1, "rgb(255 246 230 / 0)"]));
    }
  },
};

// MARK: Sakura

function bezier(a: Punto, b: Punto, c: Punto, d: Punto, t: number): Punto {
  const u = 1 - t;
  const m = (i: 0 | 1) => u * u * u * a[i] + 3 * u * u * t * b[i] + 3 * u * t * t * c[i] + t * t * t * d[i];
  return [m(0), m(1)];
}

function flor(c: Ctx, [x, y]: Punto, r: number, giro: number): void {
  for (let k = 0; k < 5; k++) {
    const a = giro + (k * TAU) / 5;
    // Cada pétalo arranca encima del centro para que la flor quede unida.
    c.fillStyle = lineal(c, [x, y], [x + Math.cos(a) * r, y + Math.sin(a) * r], [0, "#ffe3ec"], [1, "#f5a3bf"]);
    c.beginPath();
    c.ellipse(x + Math.cos(a) * r * 0.55, y + Math.sin(a) * r * 0.55, r * 0.5, r * 0.36, a, 0, TAU);
    c.fill();
  }
  circulo(c, x, y, r * 0.18, "#d94f7e");
}

const petalos = (() => {
  const a = new Azar(31);
  return Array.from({ length: 46 }, () => ({ x: a.real(), velocidad: a.real(26, 62), fase: a.real(0, 1000), vaiven: a.real(12, 42), giro: a.real(0.5, 1.9), tamano: a.real(7, 13) }));
})();

const sakura: Dibujo = {
  base(c, w, h) {
    c.fillStyle = lineal(c, [0, 0], [0, h], [0, "#fff5f8"], [1, "#f8d3e0"]);
    c.fillRect(0, 0, w, h);
    const a = new Azar(5);
    for (let i = 0; i < 10; i++) {
      const [x, y, r] = [a.real() * w, a.real() * h, a.real(40, 120)];
      circulo(c, x, y, r, radial(c, x, y, 0, r, [0, "rgb(255 183 206 / .25)"], [1, "rgb(255 183 206 / 0)"]));
    }
    const s = Math.min(w, h);
    const rama: [Punto, Punto, Punto, Punto] = [[-10, s * 0.05], [s * 0.18, s * 0.02], [s * 0.38, s * 0.2], [s * 0.55, s * 0.16]];
    const n = bezier(...rama, 0.55);
    const ramita: [Punto, Punto, Punto, Punto] = [n, [n[0] + s * 0.02, n[1] + s * 0.07], [n[0] + s * 0.08, n[1] + s * 0.13], [n[0] + s * 0.13, n[1] + s * 0.17]];
    c.strokeStyle = lineal(c, [0, 0], [0, s * 0.22], [0, "#5a3532"], [1, "#3b2321"]);
    c.lineCap = "round";
    for (const [curva, grosor] of [[rama, 9], [ramita, 4.5]] as const) {
      c.lineWidth = grosor;
      c.beginPath();
      c.moveTo(...curva[0]);
      c.bezierCurveTo(...curva[1], ...curva[2], ...curva[3]);
      c.stroke();
    }
    flor(c, bezier(...rama, 0.3), 13, 0.3);
    flor(c, bezier(...rama, 0.8), 15, 1.1);
    flor(c, bezier(...rama, 0.99), 12, 0.7);
    flor(c, bezier(...ramita, 0.55), 11, 0.2);
    flor(c, bezier(...ramita, 1), 14, 0.9);
  },
  cuadro(c, w, h, t) {
    // Pétalos con forma de gota y la muesca en la punta, como los de cerezo.
    for (const p of petalos) {
      const m = p.tamano;
      const y = ((t * p.velocidad + p.fase) % (h + 40)) - 20;
      const x = p.x * w + Math.sin(t * 0.7 + p.fase) * p.vaiven;
      c.save();
      c.translate(x, y);
      c.rotate(t * p.giro * 0.8 + p.fase);
      c.scale(Math.max(0.25, Math.abs(Math.cos(t * p.giro + p.fase))), 1);
      c.fillStyle = lineal(c, [0, -m], [0, m], [0, "#ffd3e2"], [1, "#f49ab9"]);
      c.beginPath();
      c.moveTo(0, m * 0.6);
      c.bezierCurveTo(-m * 0.7, m * 0.2, -m * 0.55, -m * 0.6, -m * 0.12, -m * 0.55);
      c.lineTo(0, -m * 0.42);
      c.lineTo(m * 0.12, -m * 0.55);
      c.bezierCurveTo(m * 0.55, -m * 0.6, m * 0.7, m * 0.2, 0, m * 0.6);
      c.fill();
      c.restore();
    }
  },
};

// MARK: Kintsugi

const grietas = (() => {
  const a = new Azar(41);
  const lista: Punto[][] = [];
  const inicios: Punto[] = [[0, 0.18], [0.35, 0], [1, 0.42], [0.7, 1], [0, 0.74], [1, 0.08]];
  for (const inicio of inicios) {
    let angulo = Math.atan2(0.5 - inicio[1], 0.5 - inicio[0]) + a.real(-0.5, 0.5);
    const trazo = (desde: Punto, pasos: number, desvio: number, corto: number, largo: number): Punto[] => {
      const puntos = [desde];
      for (let i = 0; i < pasos; i++) {
        angulo += a.real(-desvio, desvio);
        const paso = a.real(corto, largo);
        const [x, y] = puntos.at(-1)!;
        puntos.push([x + Math.cos(angulo) * paso, y + Math.sin(angulo) * paso]);
      }
      return puntos;
    };
    const grieta = trazo(inicio, 14, 0.6, 0.025, 0.06);
    lista.push(grieta);
    angulo += 1.1;
    lista.push(trazo(grieta[6]!, 6, 0.5, 0.02, 0.045));
  }
  return lista;
})();

function trazarGrietas(c: Ctx, w: number, h: number): void {
  c.beginPath();
  for (const grieta of grietas) grieta.forEach(([x, y], i) => (i === 0 ? c.moveTo(x * w, y * h) : c.lineTo(x * w, y * h)));
}

const kintsugi: Dibujo = {
  base(c, w, h) {
    c.fillStyle = radial(c, w * 0.45, h * 0.4, 0, Math.max(w, h) * 0.8, [0, "#262523"], [1, "#0d0d0c"]);
    c.fillRect(0, 0, w, h);
    c.lineCap = "round";
    c.lineJoin = "round";
    trazarGrietas(c, w, h);
    c.strokeStyle = "rgb(231 198 110 / .12)";
    c.lineWidth = 7;
    c.stroke();
  },
  cuadro(c, w, h, t) {
    const brillo = ((t * 70) % (w * 2)) - w * 0.5;
    c.lineCap = "round";
    c.lineJoin = "round";
    trazarGrietas(c, w, h);
    c.strokeStyle = lineal(c, [brillo - w * 0.4, 0], [brillo + w * 0.4, h], [0, "#7a5a1a"], [0.42, "#c9a043"], [0.5, "#fff0b8"], [0.58, "#c9a043"], [1, "#7a5a1a"]);
    c.lineWidth = 2.4;
    c.stroke();
  },
};

// MARK: Vaporwave (sin delfín)

const vaporwave: Dibujo = {
  base(c, w, h) {
    const horizonte = h * 0.62;
    c.fillStyle = lineal(c, [0, 0], [0, horizonte], [0, "#12051f"], [0.5, "#4a1468"], [1, "#c23c8e"]);
    c.fillRect(0, 0, w, horizonte);
    // Sol con franjas que se abren hacia abajo.
    const r = Math.min(w, h) * 0.2;
    const [x, y] = [w * 0.5, horizonte - r * 0.25];
    c.save();
    c.beginPath();
    c.rect(x - r, y - r, r * 2, r * 1.05);
    let franja = y + r * 0.05;
    for (let i = 0; franja < y + r; i++) {
      franja += 2 + i * 1.6;
      const banda = Math.max(4, 14 - i * 1.5);
      c.rect(x - r, franja, r * 2, banda);
      franja += banda;
    }
    c.clip();
    circulo(c, x, y, r, lineal(c, [0, y - r], [0, y + r], [0, "#ffe66d"], [1, "#ff6ad5"]));
    c.restore();
    c.fillStyle = lineal(c, [0, horizonte], [0, h], [0, "#1b0430"], [1, "#0b0118"]);
    c.fillRect(0, horizonte, w, h - horizonte);
  },
  cuadro(c, w, h, t) {
    const horizonte = h * 0.62;
    c.fillStyle = "#fff";
    for (const e of estrellas.slice(0, 70)) {
      c.globalAlpha = 0.3 + 0.5 * (0.5 + 0.5 * Math.sin(t * e.velocidad + e.fase));
      c.beginPath();
      c.arc(e.x * w, e.y * horizonte * 0.7, e.radio * 0.8, 0, TAU);
      c.fill();
    }
    c.globalAlpha = 1;
    c.beginPath();
    for (let i = -16; i <= 16; i++) {
      c.moveTo(w / 2 + i * w * 0.006, horizonte);
      c.lineTo(w / 2 + i * w * 0.09, h);
    }
    const fase = (t * 0.45) % 1;
    for (let k = 0; k < 22; k++) {
      const y = horizonte + (h - horizonte) * ((k + fase) / 22) ** 2;
      c.moveTo(0, y);
      c.lineTo(w, y);
    }
    c.strokeStyle = "rgb(255 113 206 / .22)";
    c.lineWidth = 4;
    c.stroke();
    c.strokeStyle = "rgb(255 139 218 / .85)";
    c.lineWidth = 1.1;
    c.stroke();
    c.beginPath();
    c.moveTo(0, horizonte);
    c.lineTo(w, horizonte);
    c.strokeStyle = "rgb(1 205 254 / .7)";
    c.lineWidth = 1.5;
    c.stroke();
  },
};

export const dibujos: Record<TemaID, Dibujo> = { sala, nebulosa, codigo, steampunk, sakura, kintsugi, vaporwave };

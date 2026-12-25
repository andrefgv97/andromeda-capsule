import assert from "node:assert/strict";
import { test } from "node:test";
import { type AvisosRFB, ClienteRFB } from "../fuentes/interfaz/pantalla/rfb.ts";
import { codigos } from "../fuentes/interfaz/pantalla/teclas.ts";
import { respuestaVNC, Saludo } from "../fuentes/puente/vnc.ts";

const u16 = (n: number) => [(n >> 8) & 255, n & 255];
const u32 = (n: number) => [(n >>> 24) & 255, (n >>> 16) & 255, (n >>> 8) & 255, n & 255];
const inicio = (w: number, h: number) => [...u16(w), ...u16(h), ...new Array<number>(16).fill(0), ...u32(4), 81, 69, 77, 85];
const tramo = (x: number, y: number, w: number, h: number, codigo: number) => [...u16(x), ...u16(y), ...u16(w), ...u16(h), ...u32(codigo)];

function cliente() {
  const enviado: Uint8Array[] = [];
  const visto: unknown[] = [];
  const pixeles = new Map<string, string>();
  const avisos: AvisosRFB = {
    enviar: (b) => enviado.push(b),
    tamano: (w, h) => visto.push(["tamano", w, h]),
    tramo: (x, y, w, h, p) => {
      for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) pixeles.set(`${x + i},${y + j}`, [...p.subarray((j * w + i) * 4, (j * w + i) * 4 + 4)].join());
    },
    cuadro: () => visto.push("cuadro"),
    cursor: (c) => visto.push(["cursor", c.x, c.y, c.ancho, c.alto]),
    puntero: (a) => visto.push(["puntero", a]),
    luces: (l) => visto.push(["luces", l]),
    agente: (a) => visto.push(["agente", a]),
    portapapeles: (t) => visto.push(["texto", t]),
  };
  return { c: new ClienteRFB(avisos), enviado, visto, pixeles };
}

test("lee cuadros llegados en trozos de cualquier tamaño", () => {
  const cuerpo = Array.from({ length: 5 * 3 * 4 }, (_, i) => i);
  const todo = Uint8Array.from([
    ...inicio(8, 6),
    0, 0, ...u16(3), ...tramo(2, 1, 5, 3, 0), ...cuerpo, ...tramo(1, 0, 8, 6, -257 >>> 0), ...tramo(0, 0, 0, 0, -261 >>> 0), 5,
    2,
    0, 0, ...u16(1), ...tramo(0, 0, 10, 4, -308 >>> 0), 1, 0, 0, 0, ...new Array<number>(16).fill(0),
  ]);
  for (const corte of [1, 3, 7, 64, 1000]) {
    const { c, visto, pixeles } = cliente();
    for (let i = 0; i < todo.length; i += corte) c.recibir(todo.slice(i, i + corte));
    assert.deepEqual(visto, [["tamano", 8, 6], ["puntero", true], ["luces", 5], "cuadro", ["tamano", 10, 4]], `trozos de ${corte}`);
    assert.equal(pixeles.size, 15);
    assert.equal(pixeles.get("2,1"), "0,1,2,3");
    assert.equal(pixeles.get("6,3"), "56,57,58,59");
  }
});

test("manda teclas por su código físico y pide otra resolución", () => {
  const { c, enviado } = cliente();
  c.recibir(Uint8Array.from(inicio(8, 6)));
  c.recibir(Uint8Array.from([0, 0, ...u16(1), ...tramo(0, 0, 8, 6, -308 >>> 0), 1, 0, 0, 0, ...new Array<number>(16).fill(0)]));
  enviado.length = 0;
  c.tecla(codigos.AltRight!, true);
  c.pedirTamano(1280, 720);
  assert.deepEqual([...enviado[0]!], [255, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0xb8]);
  assert.deepEqual([...enviado[1]!.subarray(0, 8)], [251, 0, 5, 0, 2, 208, 1, 0]);
});

test("con un ratón común manda cuánto se movió el puntero; con la tableta, dónde está", () => {
  const { c, enviado } = cliente();
  c.recibir(Uint8Array.from(inicio(800, 600)));
  enviado.length = 0;
  const lugar = () => {
    const b = enviado.at(-1)!;
    return [b[1], (b[2]! << 8) | b[3]!, (b[4]! << 8) | b[5]!];
  };
  c.puntero(100, 100, 0);
  assert.deepEqual(lugar(), [0, 0x7fff, 0x7fff]);
  c.puntero(110, 95, 1);
  assert.deepEqual(lugar(), [1, 0x7fff + 10, 0x7fff - 5]);
  c.recibir(Uint8Array.from([0, 0, ...u16(1), ...tramo(1, 0, 800, 600, -257 >>> 0)]));
  c.puntero(900, 95, 0);
  assert.deepEqual(lugar(), [0, 799, 95]);
});

test("las teclas de la fila de letras siguen el orden del teclado", () => {
  assert.deepEqual([codigos.KeyQ, codigos.KeyP, codigos.KeyA, codigos.KeyL, codigos.KeyZ, codigos.KeyM, codigos.Digit1, codigos.Digit0], [0x10, 0x19, 0x1e, 0x26, 0x2c, 0x32, 0x02, 0x0b]);
});

test("el saludo con clave contesta el reto de QEMU", () => {
  const enviado: Buffer[] = [];
  const s = new Saludo("clave123", (b) => enviado.push(Buffer.from(b)));
  const reto = Buffer.from("00112233445566778899aabbccddeeff", "hex");
  assert.equal(s.recibir(Buffer.from("RFB 003.0")), null);
  assert.equal(s.recibir(Buffer.concat([Buffer.from("08\n"), Buffer.from([2, 2, 1]), reto.subarray(0, 5)])), null);
  assert.equal(s.recibir(reto.subarray(5)), null);
  const sobra = s.recibir(Buffer.from([0, 0, 0, 0, 42]));
  assert.deepEqual([...sobra!], [42]);
  assert.deepEqual(enviado.map((b) => b.length), [12, 1, 16]);
  assert.deepEqual(enviado[2], respuestaVNC("clave123", reto));
  assert.notDeepEqual(respuestaVNC("clave123", reto), respuestaVNC("clave124", reto));
});

// La pantalla de la cápsula se lee y se pinta en su propio hilo: la app puede estar ocupada sin que se trabe el cuadro.
import { ClienteRFB, type CursorRemoto } from "./rfb.ts";

export type Orden =
  | { tipo: "iniciar"; lienzo: OffscreenCanvas; puerto: MessagePort; sinGL?: boolean }
  | { tipo: "tecla"; codigo: number; abajo: boolean }
  | { tipo: "puntero"; x: number; y: number; botones: number }
  | { tipo: "tamano"; ancho: number; alto: number }
  | { tipo: "ofrecer"; texto: string }
  | { tipo: "medir" };

export type Aviso =
  | { tipo: "lista" }
  | { tipo: "tamano"; ancho: number; alto: number }
  | { tipo: "primerCuadro" }
  | { tipo: "cursor"; cursor: CursorRemoto }
  | { tipo: "puntero"; absoluto: boolean }
  | { tipo: "luces"; encendidas: number }
  | { tipo: "agente"; presente: boolean }
  | { tipo: "portapapeles"; texto: string }
  | { tipo: "medida"; cuadros: number; bytes: number; conGL: boolean }
  | { tipo: "cerrada"; motivo: string };

interface Pintor {
  tamano(ancho: number, alto: number): void;
  tramo(x: number, y: number, ancho: number, alto: number, pixeles: Uint8Array): void;
  mostrar(): void;
}

const avisar = (aviso: Aviso) => postMessage(aviso);

/** Con WebGL la pantalla es una textura: los píxeles suben tal como los manda QEMU (azul, verde, rojo). */
function pintorGL(lienzo: OffscreenCanvas): Pintor | null {
  const gl = lienzo.getContext("webgl2", { alpha: false, antialias: false, depth: false, stencil: false, desynchronized: true, preserveDrawingBuffer: false, powerPreference: "low-power" });
  if (!gl) return null;
  const pieza = (tipo: number, codigo: string) => {
    const s = gl.createShader(tipo)!;
    gl.shaderSource(s, codigo);
    gl.compileShader(s);
    return s;
  };
  const programa = gl.createProgram();
  gl.attachShader(programa, pieza(gl.VERTEX_SHADER, `#version 300 es
    out vec2 p;
    void main() { vec2 e = vec2(gl_VertexID & 1, gl_VertexID >> 1); p = vec2(e.x, 1.0 - e.y); gl_Position = vec4(e * 2.0 - 1.0, 0.0, 1.0); }`));
  gl.attachShader(programa, pieza(gl.FRAGMENT_SHADER, `#version 300 es
    precision mediump float; uniform sampler2D pantalla; in vec2 p; out vec4 color;
    void main() { color = vec4(texture(pantalla, p).bgr, 1.0); }`));
  gl.linkProgram(programa);
  if (!gl.getProgramParameter(programa, gl.LINK_STATUS)) return null;
  gl.useProgram(programa);
  gl.bindVertexArray(gl.createVertexArray());
  let textura: WebGLTexture | null = null;
  return {
    tamano(ancho, alto) {
      lienzo.width = ancho;
      lienzo.height = alto;
      gl.viewport(0, 0, ancho, alto);
      gl.deleteTexture(textura);
      textura = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, textura);
      gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGBA8, ancho, alto);
      for (const [clave, valor] of [[gl.TEXTURE_MIN_FILTER, gl.NEAREST], [gl.TEXTURE_MAG_FILTER, gl.NEAREST], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]] as const) {
        gl.texParameteri(gl.TEXTURE_2D, clave, valor);
      }
    },
    tramo(x, y, ancho, alto, pixeles) {
      gl.texSubImage2D(gl.TEXTURE_2D, 0, x, y, ancho, alto, gl.RGBA, gl.UNSIGNED_BYTE, pixeles);
    },
    mostrar() {
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    },
  };
}

/** Sin tarjeta de video que ayude, el lienzo de siempre: hay que voltear los colores de cada píxel. */
function pintorSimple(lienzo: OffscreenCanvas): Pintor {
  const ctx = lienzo.getContext("2d", { alpha: false, desynchronized: true })!;
  return {
    tamano(ancho, alto) {
      lienzo.width = ancho;
      lienzo.height = alto;
    },
    tramo(x, y, ancho, alto, pixeles) {
      const alineados = pixeles.byteOffset % 4 === 0 ? pixeles : pixeles.slice();
      const origen = new Uint32Array(alineados.buffer, alineados.byteOffset, ancho * alto);
      const destino = new Uint32Array(ancho * alto);
      for (let i = 0; i < origen.length; i++) {
        const p = origen[i]!;
        destino[i] = 0xff000000 | ((p & 0xff) << 16) | (p & 0xff00) | ((p >>> 16) & 0xff);
      }
      ctx.putImageData(new ImageData(new Uint8ClampedArray(destino.buffer), ancho, alto), x, y);
    },
    mostrar() {},
  };
}

let cliente: ClienteRFB | null = null;
let pendiente = false;
let cuadros = 0;
let bytes = 0;
let conGL = false;
let primero = true;

function iniciar(lienzo: OffscreenCanvas, puerto: MessagePort, sinGL: boolean): void {
  const gl = sinGL ? null : pintorGL(lienzo);
  conGL = gl !== null;
  const pintor = gl ?? pintorSimple(lienzo);
  if (gl) {
    lienzo.addEventListener("webglcontextlost", (e) => {
      e.preventDefault();
      avisar({ tipo: "cerrada", motivo: "webgl" });
    });
  }
  const mostrar = () => {
    pendiente = false;
    pintor.mostrar();
    if (primero) {
      primero = false;
      avisar({ tipo: "primerCuadro" });
    }
  };
  const nuevo = new ClienteRFB({
    enviar: (x) => puerto.postMessage(x),
    tamano(ancho, alto) {
      pintor.tamano(ancho, alto);
      avisar({ tipo: "tamano", ancho, alto });
    },
    tramo: (x, y, ancho, alto, pixeles) => pintor.tramo(x, y, ancho, alto, pixeles),
    cuadro() {
      cuadros += 1;
      if (pendiente) return;
      pendiente = true;
      requestAnimationFrame(mostrar);
    },
    cursor: (cursor) => avisar({ tipo: "cursor", cursor }),
    puntero: (absoluto) => avisar({ tipo: "puntero", absoluto }),
    luces: (encendidas) => avisar({ tipo: "luces", encendidas }),
    agente: (presente) => avisar({ tipo: "agente", presente }),
    portapapeles: (texto) => avisar({ tipo: "portapapeles", texto }),
  });
  puerto.onmessage = ({ data }: MessageEvent<Uint8Array | { lista: true } | { cerrado: string }>) => {
    if (data instanceof Uint8Array) {
      bytes += data.length;
      try {
        nuevo.recibir(data);
      } catch (error) {
        puerto.close();
        avisar({ tipo: "cerrada", motivo: (error as Error).message });
      }
    } else if ("lista" in data) {
      cliente = nuevo;
      avisar({ tipo: "lista" });
    } else {
      avisar({ tipo: "cerrada", motivo: data.cerrado });
    }
  };
}

onmessage = ({ data }: MessageEvent<Orden>) => {
  switch (data.tipo) {
    case "iniciar":
      iniciar(data.lienzo, data.puerto, data.sinGL ?? false);
      break;
    case "tecla":
      cliente?.tecla(data.codigo, data.abajo);
      break;
    case "puntero":
      cliente?.puntero(data.x, data.y, data.botones);
      break;
    case "tamano":
      cliente?.pedirTamano(data.ancho, data.alto);
      break;
    case "ofrecer":
      cliente?.ofrecer(data.texto);
      break;
    case "medir":
      avisar({ tipo: "medida", cuadros, bytes, conGL });
      break;
  }
};

import { execFile } from "node:child_process";
import { randomUUID } from "node:crypto";
import fs from "node:fs";
import http from "node:http";
import net from "node:net";
import path from "node:path";
import { pipeline } from "node:stream/promises";
import { promisify } from "node:util";
import { A_MEDIAS } from "./esclusa.ts";
import { paginaCarpeta } from "./pagina-carpetas.ts";
import { enWindows } from "./rutas.ts";

/** Una carpeta de la computadora que la cápsula puede ver. */
export interface RaizCompartida {
  nombre: string;
  carpeta: string;
  soloLectura: boolean;
}

export interface OpcionesServidor {
  capsula: () => string;
  raices: () => RaizCompartida[];
  /** El proceso de QEMU de la cápsula: solo él puede entrar. */
  pid: () => number | null;
  alCambiar: () => void;
  /** Texto que se copió en la cápsula y va al portapapeles de la computadora. */
  alCopiar: (texto: string) => void;
}

/** Aquí manda la cápsula lo que copia cuando su agente no puede (KDE Plasma con Wayland). */
export const RUTA_PORTAPAPELES = "/.portapapeles";
const TEXTO_MAXIMO = 4 * 1024 ** 2;

/** Con esta dirección ve la cápsula a la computadora donde corre. */
export const ANFITRION = "10.0.2.2";

interface Lugar {
  raiz: RaizCompartida;
  ruta: string;
  /** Está en la carpeta principal: no se puede borrar ni mover. */
  esRaiz: boolean;
}

class ErrorHTTP extends Error {
  readonly codigo: number;
  constructor(codigo: number) {
    super(http.STATUS_CODES[codigo] ?? "Error");
    this.codigo = codigo;
  }
}

/**
 * Las carpetas de la cápsula (la esclusa y la compartida) por HTTP y WebDAV: se abren en cualquier navegador o en el
 * administrador de archivos, sin instalar nada en la cápsula, sea cual sea la computadora.
 *
 * Escucha solo en esta computadora (127.0.0.1) y solo atiende conexiones del QEMU de su cápsula: ni otros programas,
 * ni otras cápsulas, ni las páginas del navegador pueden entrar.
 */
export class ServidorCarpetas {
  puerto = 0;
  private servidor: http.Server | null = null;
  private readonly permisos = new WeakMap<net.Socket, Promise<boolean>>();

  constructor(private readonly o: OpcionesServidor) {}

  get direccion(): string | null {
    return this.puerto ? `http://${ANFITRION}:${this.puerto}` : null;
  }

  /** Abre en el puerto preferido o en el siguiente que esté libre. */
  async abrir(preferido: number): Promise<void> {
    if (this.servidor) return;
    const servidor = http.createServer({ requestTimeout: 0, headersTimeout: 30_000, keepAliveTimeout: 20_000 }, (pedido, respuesta) => {
      this.atender(pedido, respuesta).catch((error: unknown) => {
        const codigo = error instanceof ErrorHTTP ? error.codigo : codigoDe(error);
        if (!respuesta.headersSent) {
          respuesta.writeHead(codigo, { "Content-Type": "text/plain; charset=utf-8", Connection: "close" });
          respuesta.end(`${codigo} ${http.STATUS_CODES[codigo] ?? ""}\n`);
        } else {
          respuesta.destroy();
        }
      });
    });
    servidor.on("connection", (socket) => this.permisos.set(socket, this.esDeLaCapsula(socket)));
    for (let i = 0; i < 40; i++) {
      const puerto = preferido + i;
      const listo = await new Promise<boolean>((bien) => {
        const fallo = () => bien(false);
        servidor.once("error", fallo);
        servidor.listen({ port: puerto, host: "127.0.0.1", exclusive: true }, () => {
          servidor.off("error", fallo);
          bien(true);
        });
      });
      if (listo) {
        this.puerto = puerto;
        this.servidor = servidor;
        servidor.on("error", () => {});
        return;
      }
    }
  }

  cerrar(): void {
    this.servidor?.close();
    this.servidor?.closeAllConnections();
    this.servidor = null;
    this.puerto = 0;
  }

  // MARK: Quién llama

  private async esDeLaCapsula(socket: net.Socket): Promise<boolean> {
    const pid = this.o.pid();
    if (!pid || !socket.remotePort) return false;
    try {
      return enWindows ? await duenoEnWindows(socket.remotePort, this.puerto, pid) : duenoEnLinux(socket.remotePort, this.puerto, pid);
    } catch {
      return false;
    }
  }

  // MARK: Rutas

  private lugar(url: string): Lugar | null {
    const partes = segmentos(url);
    if (partes.length === 0) return null;
    const raiz = this.o.raices().find((r) => r.nombre === partes[0]);
    if (!raiz) throw new ErrorHTTP(404);
    const ruta = path.join(raiz.carpeta, ...partes.slice(1));
    // Ni un enlace simbólico saca de la carpeta compartida.
    const real = fs.realpathSync(raiz.carpeta);
    let existente = ruta;
    while (!fs.existsSync(existente) && existente !== raiz.carpeta) existente = path.dirname(existente);
    const donde = fs.realpathSync(existente);
    if (donde !== real && !donde.startsWith(real.endsWith(path.sep) ? real : real + path.sep)) throw new ErrorHTTP(403);
    return { raiz, ruta, esRaiz: partes.length === 1 };
  }

  private paraEscribir(url: string): Lugar {
    const lugar = this.lugar(url);
    if (!lugar || lugar.raiz.soloLectura || lugar.esRaiz) throw new ErrorHTTP(403);
    return lugar;
  }

  // MARK: Pedidos

  private async atender(pedido: http.IncomingMessage, respuesta: http.ServerResponse): Promise<void> {
    if (!(await this.permisos.get(pedido.socket))) throw new ErrorHTTP(403);
    // Una página web abierta en la cápsula no puede usar esta dirección a escondidas.
    const origen = pedido.headers.origin;
    if (pedido.headers.host !== `${ANFITRION}:${this.puerto}` || (origen && origen !== this.direccion)) throw new ErrorHTTP(403);
    respuesta.setHeader("Cache-Control", "no-store");
    respuesta.setHeader("X-Content-Type-Options", "nosniff");
    const url = pedido.url ?? "/";
    switch (pedido.method) {
      case "OPTIONS":
        respuesta.writeHead(200, {
          Allow: "OPTIONS, GET, HEAD, PUT, DELETE, MKCOL, COPY, MOVE, PROPFIND, PROPPATCH, LOCK, UNLOCK",
          DAV: "1, 2",
          "MS-Author-Via": "DAV",
          "Content-Length": 0,
        });
        respuesta.end();
        return;
      case "GET":
      case "HEAD":
        return this.leer(pedido, respuesta, url);
      case "PROPFIND":
        return this.propiedades(pedido, respuesta, url);
      case "PROPPATCH":
        return this.cambiarPropiedades(pedido, respuesta, url);
      case "PUT":
        if (url === RUTA_PORTAPAPELES) return this.copiar(pedido, respuesta);
        return this.escribir(pedido, respuesta, url);
      case "MKCOL": {
        const { ruta } = this.paraEscribir(url);
        if (fs.existsSync(ruta)) throw new ErrorHTTP(405);
        await fs.promises.mkdir(ruta).catch((e: NodeJS.ErrnoException) => {
          throw e.code === "ENOENT" ? new ErrorHTTP(409) : e;
        });
        return this.hecho(respuesta, 201);
      }
      case "DELETE": {
        const { ruta } = this.paraEscribir(url);
        if (!fs.existsSync(ruta)) throw new ErrorHTTP(404);
        await fs.promises.rm(ruta, { recursive: true });
        return this.hecho(respuesta, 204);
      }
      case "MOVE":
      case "COPY":
        return this.mover(pedido, respuesta, url);
      case "LOCK": {
        // Los candados son de cortesía: hay un solo visitante, la cápsula. Windows los pide para escribir.
        this.paraEscribir(url);
        const clave = `opaquelocktoken:${randomUUID()}`;
        await vaciarCuerpo(pedido);
        const cuerpo = `<?xml version="1.0" encoding="utf-8"?>\n<D:prop xmlns:D="DAV:"><D:lockdiscovery><D:activelock><D:locktype><D:write/></D:locktype>`
          + `<D:lockscope><D:exclusive/></D:lockscope><D:depth>0</D:depth><D:timeout>Second-3600</D:timeout>`
          + `<D:locktoken><D:href>${clave}</D:href></D:locktoken></D:activelock></D:lockdiscovery></D:prop>`;
        respuesta.writeHead(200, { "Content-Type": 'application/xml; charset="utf-8"', "Lock-Token": `<${clave}>` });
        respuesta.end(cuerpo);
        return;
      }
      case "UNLOCK":
        respuesta.writeHead(204);
        respuesta.end();
        return;
      default:
        throw new ErrorHTTP(405);
    }
  }

  private async copiar(pedido: http.IncomingMessage, respuesta: http.ServerResponse): Promise<void> {
    const trozos: Buffer[] = [];
    let largo = 0;
    // Lo que sobra se lee y se tira: si se corta a la mitad, quien lo manda ve un error de red y no la respuesta.
    for await (const trozo of pedido as AsyncIterable<Buffer>) {
      largo += trozo.length;
      if (largo <= TEXTO_MAXIMO) trozos.push(trozo);
    }
    if (largo > TEXTO_MAXIMO) throw new ErrorHTTP(413);
    const texto = Buffer.concat(trozos).toString("utf8");
    if (texto) this.o.alCopiar(texto);
    respuesta.writeHead(204);
    respuesta.end();
  }

  private hecho(respuesta: http.ServerResponse, codigo: number): void {
    respuesta.writeHead(codigo, { "Content-Length": 0 });
    respuesta.end();
    this.o.alCambiar();
  }

  private async leer(pedido: http.IncomingMessage, respuesta: http.ServerResponse, url: string): Promise<void> {
    const lugar = this.lugar(url);
    const datos = lugar ? await fs.promises.stat(lugar.ruta) : null;
    if (!lugar || datos!.isDirectory()) {
      const camino = segmentos(url);
      if (!url.split("?")[0]!.endsWith("/")) {
        respuesta.writeHead(301, { Location: `${direccionDe(camino)}/`, "Content-Length": 0 });
        respuesta.end();
        return;
      }
      const pagina = paginaCarpeta({
        capsula: this.o.capsula(),
        direccion: this.direccion!.slice("http://".length),
        camino,
        soloLectura: lugar?.raiz.soloLectura ?? true,
        raices: this.o.raices(),
        entradas: lugar ? listar(lugar.ruta) : [],
      });
      respuesta.writeHead(200, {
        "Content-Type": "text/html; charset=utf-8",
        "Content-Length": Buffer.byteLength(pagina),
        "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data:; connect-src 'self'; frame-ancestors 'none'",
      });
      respuesta.end(pedido.method === "HEAD" ? undefined : pagina);
      return;
    }
    if (!datos!.isFile()) throw new ErrorHTTP(403);
    const total = datos!.size;
    const cabeceras: http.OutgoingHttpHeaders = {
      "Content-Type": tipoDe(lugar.ruta),
      "Last-Modified": datos!.mtime.toUTCString(),
      ETag: etiqueta(datos!),
      "Accept-Ranges": "bytes",
      // Un HTML de la carpeta se ve, pero sin poder tocar las carpetas.
      "Content-Security-Policy": "sandbox",
    };
    const tramo = /^bytes=(\d*)-(\d*)$/.exec(pedido.headers.range ?? "");
    let desde = 0;
    let hasta = total - 1;
    let codigo = 200;
    if (tramo && (tramo[1] || tramo[2])) {
      if (tramo[1]) {
        desde = Number(tramo[1]);
        if (tramo[2]) hasta = Math.min(hasta, Number(tramo[2]));
      } else {
        desde = Math.max(0, total - Number(tramo[2]));
      }
      if (desde > hasta || desde >= total) {
        respuesta.writeHead(416, { "Content-Range": `bytes */${total}`, "Content-Length": 0 });
        respuesta.end();
        return;
      }
      codigo = 206;
      cabeceras["Content-Range"] = `bytes ${desde}-${hasta}/${total}`;
    }
    cabeceras["Content-Length"] = total === 0 ? 0 : hasta - desde + 1;
    respuesta.writeHead(codigo, cabeceras);
    if (pedido.method === "HEAD" || total === 0) {
      respuesta.end();
      return;
    }
    await pipeline(fs.createReadStream(lugar.ruta, { start: desde, end: hasta, highWaterMark: 1 << 20 }), respuesta);
  }

  private async escribir(pedido: http.IncomingMessage, respuesta: http.ServerResponse, url: string): Promise<void> {
    const { ruta } = this.paraEscribir(url);
    const carpeta = path.dirname(ruta);
    if (!fs.existsSync(carpeta)) throw new ErrorHTTP(409);
    const existia = fs.existsSync(ruta);
    if (existia && fs.statSync(ruta).isDirectory()) throw new ErrorHTTP(405);
    // Se escribe aparte y se cambia al final: un envío cortado no estropea el archivo que ya estaba.
    const temporal = path.join(carpeta, `${A_MEDIAS}${randomUUID()}`);
    try {
      await pipeline(pedido, fs.createWriteStream(temporal, { highWaterMark: 1 << 20 }));
      const largo = Number(pedido.headers["content-length"]);
      if (Number.isFinite(largo) && fs.statSync(temporal).size !== largo) throw new ErrorHTTP(400);
      const cuando = Number(pedido.headers["x-oc-mtime"]);
      if (Number.isFinite(cuando) && cuando > 0) await fs.promises.utimes(temporal, cuando, cuando);
      await fs.promises.rename(temporal, ruta);
    } catch (error) {
      fs.rmSync(temporal, { force: true });
      throw error;
    }
    this.hecho(respuesta, existia ? 204 : 201);
  }

  private async mover(pedido: http.IncomingMessage, respuesta: http.ServerResponse, url: string): Promise<void> {
    const mueve = pedido.method === "MOVE";
    const origen = mueve ? this.paraEscribir(url) : this.lugar(url);
    if (!origen || origen.esRaiz) throw new ErrorHTTP(403);
    if (!fs.existsSync(origen.ruta)) throw new ErrorHTTP(404);
    const texto = pedido.headers.destination;
    if (typeof texto !== "string") throw new ErrorHTTP(400);
    let destinoURL = texto;
    if (/^https?:/i.test(texto)) {
      const absoluta = new URL(texto);
      if (absoluta.host !== `${ANFITRION}:${this.puerto}`) throw new ErrorHTTP(502);
      destinoURL = absoluta.pathname;
    }
    const destino = this.paraEscribir(destinoURL);
    if (destino.ruta === origen.ruta || destino.ruta.startsWith(origen.ruta + path.sep)) throw new ErrorHTTP(403);
    if (!fs.existsSync(path.dirname(destino.ruta))) throw new ErrorHTTP(409);
    const existia = fs.existsSync(destino.ruta);
    if (existia) {
      if (pedido.headers.overwrite === "F") throw new ErrorHTTP(412);
      await fs.promises.rm(destino.ruta, { recursive: true });
    }
    if (mueve) {
      try {
        await fs.promises.rename(origen.ruta, destino.ruta);
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code !== "EXDEV") throw error;
        await fs.promises.cp(origen.ruta, destino.ruta, { recursive: true, preserveTimestamps: true });
        await fs.promises.rm(origen.ruta, { recursive: true });
      }
    } else {
      await fs.promises.cp(origen.ruta, destino.ruta, { recursive: pedido.headers.depth !== "0", preserveTimestamps: true });
    }
    this.hecho(respuesta, existia ? 204 : 201);
  }

  // MARK: WebDAV

  private async propiedades(pedido: http.IncomingMessage, respuesta: http.ServerResponse, url: string): Promise<void> {
    await vaciarCuerpo(pedido);
    const profundidad = pedido.headers.depth === "0" ? 0 : 1;
    const camino = segmentos(url);
    const lugar = this.lugar(url);
    const respuestas: string[] = [];
    if (!lugar) {
      respuestas.push(ficha("/", this.o.capsula(), null, null));
      if (profundidad) {
        for (const raiz of this.o.raices()) {
          respuestas.push(ficha(`${direccionDe([raiz.nombre])}/`, raiz.nombre, await fs.promises.stat(raiz.carpeta), libres(raiz.carpeta)));
        }
      }
    } else {
      const datos = await fs.promises.stat(lugar.ruta);
      const base = direccionDe(camino);
      respuestas.push(ficha(datos.isDirectory() ? `${base}/` : base, camino.at(-1)!, datos, datos.isDirectory() ? libres(lugar.ruta) : null));
      if (profundidad && datos.isDirectory()) {
        for (const entrada of listar(lugar.ruta)) {
          const direccion = `${base}/${encodeURIComponent(entrada.nombre)}`;
          respuestas.push(ficha(entrada.datos.isDirectory() ? `${direccion}/` : direccion, entrada.nombre, entrada.datos, null));
        }
      }
    }
    const cuerpo = `<?xml version="1.0" encoding="utf-8"?>\n<D:multistatus xmlns:D="DAV:">\n${respuestas.join("\n")}\n</D:multistatus>\n`;
    respuesta.writeHead(207, { "Content-Type": 'application/xml; charset="utf-8"', "Content-Length": Buffer.byteLength(cuerpo) });
    respuesta.end(cuerpo);
  }

  private async cambiarPropiedades(pedido: http.IncomingMessage, respuesta: http.ServerResponse, url: string): Promise<void> {
    await vaciarCuerpo(pedido);
    this.paraEscribir(url);
    // Las fechas y atributos que manda Windows se dan por recibidos.
    const cuerpo = `<?xml version="1.0" encoding="utf-8"?>\n<D:multistatus xmlns:D="DAV:"><D:response><D:href>${xml(direccionDe(segmentos(url)))}</D:href>`
      + "<D:propstat><D:prop/><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response></D:multistatus>\n";
    respuesta.writeHead(207, { "Content-Type": 'application/xml; charset="utf-8"', "Content-Length": Buffer.byteLength(cuerpo) });
    respuesta.end(cuerpo);
  }
}

// MARK: - Ayudantes

/** Las partes de una dirección, ya sin códigos. Rechaza las que intenten salirse o usar nombres raros. */
export function segmentos(url: string): string[] {
  const camino = url.split("?")[0]!.split("#")[0]!;
  let partes: string[];
  try {
    partes = camino.split("/").filter((x) => x !== "").map((x) => decodeURIComponent(x));
  } catch {
    throw new ErrorHTTP(400);
  }
  for (const parte of partes) {
    if (parte === "." || parte === ".." || /[/\\\u0000]/.test(parte) || parte.startsWith(A_MEDIAS)) throw new ErrorHTTP(400);
    if (enWindows && (/[<>:"|?*\u0001-\u001f]/.test(parte) || /[. ]$/.test(parte) || /^(con|prn|aux|nul|com\d|lpt\d)(\.|$)/i.test(parte))) {
      throw new ErrorHTTP(400);
    }
  }
  return partes;
}

export const direccionDe = (partes: string[]) => partes.map((x) => `/${encodeURIComponent(x)}`).join("");

export interface Entrada {
  nombre: string;
  datos: fs.Stats;
}

function listar(carpeta: string): Entrada[] {
  const lista: Entrada[] = [];
  for (const nombre of fs.readdirSync(carpeta)) {
    if (nombre.startsWith(A_MEDIAS)) continue;
    try {
      const datos = fs.statSync(path.join(carpeta, nombre));
      if (datos.isFile() || datos.isDirectory()) lista.push({ nombre, datos });
    } catch {
      // Un enlace roto, o algo que se borró mientras se leía.
    }
  }
  return lista.sort((a, b) => Number(b.datos.isDirectory()) - Number(a.datos.isDirectory()) || a.nombre.localeCompare(b.nombre, undefined, { numeric: true }));
}

function libres(carpeta: string): { libres: number; usados: number } | null {
  try {
    const d = fs.statfsSync(carpeta);
    return { libres: d.bavail * d.bsize, usados: (d.blocks - d.bfree) * d.bsize };
  } catch {
    return null;
  }
}

const xml = (texto: string) => texto.replace(/[<>&'"\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, (x) => `&#${x.charCodeAt(0)};`);
const etiqueta = (d: fs.Stats) => `"${d.size.toString(16)}-${Math.round(d.mtimeMs).toString(16)}"`;

function ficha(direccion: string, nombre: string, datos: fs.Stats | null, espacio: { libres: number; usados: number } | null): string {
  const esCarpeta = datos === null || datos.isDirectory();
  const fecha = datos?.mtime ?? new Date();
  const propiedades = [
    `<D:displayname>${xml(nombre)}</D:displayname>`,
    `<D:resourcetype>${esCarpeta ? "<D:collection/>" : ""}</D:resourcetype>`,
    `<D:getlastmodified>${fecha.toUTCString()}</D:getlastmodified>`,
    `<D:creationdate>${(datos?.birthtimeMs ? datos.birthtime : fecha).toISOString()}</D:creationdate>`,
  ];
  if (!esCarpeta && datos) {
    propiedades.push(`<D:getcontentlength>${datos.size}</D:getcontentlength>`, `<D:getcontenttype>${tipoDe(nombre)}</D:getcontenttype>`,
      `<D:getetag>${etiqueta(datos)}</D:getetag>`);
  }
  if (espacio) {
    propiedades.push(`<D:quota-available-bytes>${espacio.libres}</D:quota-available-bytes>`, `<D:quota-used-bytes>${espacio.usados}</D:quota-used-bytes>`);
  }
  propiedades.push("<D:supportedlock><D:lockentry><D:lockscope><D:exclusive/></D:lockscope><D:locktype><D:write/></D:locktype></D:lockentry></D:supportedlock>");
  return `<D:response><D:href>${xml(direccion)}</D:href><D:propstat><D:prop>${propiedades.join("")}</D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>`;
}

async function vaciarCuerpo(pedido: http.IncomingMessage): Promise<void> {
  let total = 0;
  for await (const trozo of pedido) {
    total += (trozo as Buffer).length;
    if (total > 1 << 20) throw new ErrorHTTP(413);
  }
}

function codigoDe(error: unknown): number {
  switch ((error as NodeJS.ErrnoException)?.code) {
    case "ENOENT":
    case "ENOTDIR":
      return 404;
    case "EACCES":
    case "EPERM":
    case "EROFS":
      return 403;
    case "ENOSPC":
    case "EDQUOT":
      return 507;
    case "EBUSY":
      return 423;
    default:
      return 500;
  }
}

const tipos: Record<string, string> = {
  txt: "text/plain; charset=utf-8", md: "text/plain; charset=utf-8", log: "text/plain; charset=utf-8", csv: "text/csv; charset=utf-8",
  html: "text/html; charset=utf-8", htm: "text/html; charset=utf-8", json: "application/json", pdf: "application/pdf",
  png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg", gif: "image/gif", webp: "image/webp", svg: "image/svg+xml",
  mp3: "audio/mpeg", wav: "audio/wav", ogg: "audio/ogg", flac: "audio/flac", m4a: "audio/mp4",
  mp4: "video/mp4", webm: "video/webm", mkv: "video/x-matroska", zip: "application/zip", gz: "application/gzip",
};

function tipoDe(ruta: string): string {
  return tipos[path.extname(ruta).slice(1).toLowerCase()] ?? "application/octet-stream";
}

/** Si el otro extremo de una conexión local es de ese proceso, según /proc. */
export function duenoEnLinux(remoto: number, local: number, pid: number): boolean {
  const hex = (n: number) => n.toString(16).toUpperCase().padStart(4, "0");
  // En /proc/net/tcp, la conexión vista desde quien llamó: su puerto a la izquierda y el nuestro a la derecha.
  const linea = fs.readFileSync("/proc/net/tcp", "utf8").split("\n").map((x) => x.trim().split(/\s+/))
    .find((x) => x[1] === `0100007F:${hex(remoto)}` && x[2] === `0100007F:${hex(local)}`);
  const inodo = linea?.[9];
  if (!inodo || inodo === "0") return false;
  const carpeta = `/proc/${pid}/fd`;
  return fs.readdirSync(carpeta).some((fd) => {
    try {
      return fs.readlinkSync(`${carpeta}/${fd}`) === `socket:[${inodo}]`;
    } catch {
      return false;
    }
  });
}

async function duenoEnWindows(remoto: number, local: number, pid: number): Promise<boolean> {
  const netstat = path.join(process.env.SystemRoot ?? "C:\\Windows", "System32", "netstat.exe");
  const { stdout } = await promisify(execFile)(netstat, ["-ano", "-p", "TCP"], { windowsHide: true, timeout: 10_000, maxBuffer: 1 << 24 });
  return stdout.split("\n").map((x) => x.trim().split(/\s+/))
    .some((x) => x[1] === `127.0.0.1:${remoto}` && x[2] === `127.0.0.1:${local}` && Number(x.at(-1)) === pid);
}

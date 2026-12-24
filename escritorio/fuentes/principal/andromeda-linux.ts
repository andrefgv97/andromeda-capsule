import { net } from "electron";
import { EventEmitter } from "node:events";
import fs from "node:fs";
import path from "node:path";
import { Worker } from "node:worker_threads";
import * as formato from "../comun/formato.ts";
import type { EstadoLinux, ManifiestoLinux } from "../comun/tipos.ts";
import { espacioLibre } from "./discos.ts";
import { t } from "./idioma.ts";
import type { AvisoISO, OrdenISO } from "./iso-trabajador.ts";
import { isos } from "./rutas.ts";

const REPOSITORIO = "andrefgv97/andromeda-linux";
const ARQUITECTURA = "x86_64";
const PREFIJO = "andromeda-linux-";
const SUFIJO = `-${ARQUITECTURA}.iso`;
const HOLGURA = 512 * 1024 * 1024;

class Cancelada extends Error {}

/** Andromeda Linux: busca en GitHub la última versión publicada, la baja en partes, la revisa y la deja lista. */
export class AndromedaLinux extends EventEmitter<{ cambio: []; lista: [iso: string, capsula: string | null] }> {
  estado: EstadoLinux = {
    fase: "sinRevisar", mensaje: null, version: null, tamano: 0, partes: 0, parte: 0, hecho: 0, porSegundo: 0,
    isoLocal: null, versionLocal: null, hayNueva: false,
  };
  private manifiesto: ManifiestoLinux | null = null;
  private direccion = "";
  private capsula: string | null = null;
  private cancelar: AbortController | null = null;

  constructor(private readonly agente: string, private readonly enUso: () => string[]) {
    super();
    this.leerLocal();
  }

  private poner(cambios: Partial<EstadoLinux>): void {
    this.estado = { ...this.estado, ...cambios };
    this.emit("cambio");
  }

  private static version(archivo: string): string {
    return path.basename(archivo).slice(PREFIJO.length, -SUFIJO.length);
  }

  /** La ISO completa más nueva que ya está aquí (las que van a medias terminan en «.parcial»). */
  private leerLocal(): void {
    let lista: string[] = [];
    try {
      lista = fs.readdirSync(isos).filter((x) => x.startsWith(PREFIJO) && x.endsWith(SUFIJO));
    } catch {
      lista = [];
    }
    lista.sort((a, b) => formato.compararVersiones(AndromedaLinux.version(b), AndromedaLinux.version(a)));
    const versionLocal = lista[0] ? AndromedaLinux.version(lista[0]) : null;
    this.estado = {
      ...this.estado,
      isoLocal: lista[0] ? path.join(isos, lista[0]) : null,
      versionLocal,
      hayNueva: this.manifiesto !== null && (versionLocal === null || formato.compararVersiones(this.manifiesto.version, versionLocal) > 0),
    };
  }

  private get ocupado(): boolean {
    return this.estado.fase === "buscando" || this.estado.fase === "descargando" || this.estado.fase === "revisando";
  }

  private pedir(url: string, opciones: RequestInit = {}): Promise<Response> {
    return net.fetch(url, { ...opciones, headers: { "User-Agent": this.agente, ...(opciones.headers as Record<string, string>) } });
  }

  /** La dirección a la que redirige otra, sin abrirla. */
  private adondeLleva(url: string): Promise<string> {
    return new Promise((bien, mal) => {
      const pedido = net.request({ url, method: "HEAD", redirect: "manual" });
      const plazo = setTimeout(() => {
        mal(new DOMException("", "TimeoutError"));
        pedido.abort();
      }, 30_000);
      const listo = (destino: string) => {
        clearTimeout(plazo);
        bien(destino);
      };
      pedido.setHeader("User-Agent", this.agente);
      pedido.on("redirect", (_codigo, _metodo, destino) => {
        listo(destino);
        pedido.abort();
      });
      pedido.on("response", (respuesta) => {
        clearTimeout(plazo);
        if (respuesta.statusCode === 200 || respuesta.statusCode === 404) bien("");
        else mal(new Error(t(`GitHub respondió con el código ${respuesta.statusCode}.`, `GitHub answered with code ${respuesta.statusCode}.`)));
        respuesta.on("data", () => {});
      });
      pedido.on("error", (error) => {
        clearTimeout(plazo);
        mal(error);
      });
      pedido.end();
    });
  }

  // MARK: Buscar

  /** La página de GitHub no tiene el límite de consultas de su API: `releases/latest` lleva a la última etiqueta. */
  async revisar(forzar = false): Promise<void> {
    if (this.ocupado || (this.estado.fase === "listo" && !forzar)) return;
    this.poner({ fase: "buscando", mensaje: null });
    try {
      const senal = AbortSignal.timeout(30_000);
      const destino = await this.adondeLleva(`https://github.com/${REPOSITORIO}/releases/latest`);
      const etiqueta = /\/releases\/tag\/([^/?#]+)$/.exec(destino)?.[1];
      if (!etiqueta) {
        throw new Error(t("Andromeda Linux todavía no tiene una versión publicada en GitHub.", "Andromeda Linux doesn't have a published version on GitHub yet."));
      }
      const version = decodeURIComponent(etiqueta).replace(/^v/, "");
      const base = `https://github.com/${REPOSITORIO}/releases/download/${etiqueta}/`;
      const respuesta = await this.pedir(`${base}${encodeURIComponent(`${PREFIJO}${version}-${ARQUITECTURA}.json`)}`, { signal: senal });
      if (respuesta.status === 404) {
        throw new Error(t(`La versión ${version} de Andromeda Linux no trae ISO para esta computadora (${ARQUITECTURA}).`,
          `Andromeda Linux ${version} has no ISO for this computer (${ARQUITECTURA}).`));
      }
      if (!respuesta.ok) throw new Error(t(`GitHub respondió con el código ${respuesta.status}.`, `GitHub answered with code ${respuesta.status}.`));
      const manifiesto = revisarManifiesto(await respuesta.json());
      if (!manifiesto) {
        throw new Error(t("El manifiesto de Andromeda Linux no está completo, así que no lo usé.", "Andromeda Linux's manifest isn't complete, so I didn't use it."));
      }
      this.manifiesto = manifiesto;
      this.direccion = base;
      this.leerLocal();
      this.poner({ fase: "listo", version: manifiesto.version, tamano: manifiesto.tamano, partes: manifiesto.partes.length });
    } catch (error) {
      const e = error as Error;
      const deRed = e.name === "TimeoutError" || /net::|fetch failed/i.test(e.message);
      this.poner({ fase: "falla", mensaje: deRed ? t("No pude conectarme con GitHub. Revisa tu conexión.", "Couldn't reach GitHub. Check your connection.") : e.message });
    }
  }

  // MARK: Descargar

  /** Baja la última versión. `capsula`: a cuál conectarle la ISO al terminar. */
  async descargar(capsula: string | null): Promise<void> {
    if (capsula) this.capsula = capsula;
    if (this.ocupado) return;
    if (!this.manifiesto) await this.revisar(true);
    const m = this.manifiesto;
    if (!m) return;
    const cancelar = new AbortController();
    this.cancelar = cancelar;
    const parcial = path.join(isos, `${m.archivo}.parcial`);
    let hilo: Worker | null = null;
    this.poner({ fase: "revisando", mensaje: null, hecho: 0, parte: 0, porSegundo: 0 });
    try {
      fs.mkdirSync(isos, { recursive: true });
      // Lo que quedó a medias de otras versiones ya no sirve.
      for (const otro of fs.readdirSync(isos)) {
        if (otro.endsWith(".parcial") && otro !== path.basename(parcial)) fs.rmSync(path.join(isos, otro), { force: true });
      }
      hilo = new Worker(path.join(__dirname, "iso-trabajador.js"));
      await this.bajar(m, parcial, hilo, cancelar.signal);
      const iso = path.join(isos, m.archivo);
      fs.rmSync(iso, { force: true });
      fs.renameSync(parcial, iso);
      this.leerLocal();
      this.poner({ fase: "listo", hecho: 0 });
      this.emit("lista", iso, this.capsula);
      this.capsula = null;
      this.borrarAnteriores(iso);
    } catch (error) {
      if (error instanceof Cancelada || cancelar.signal.aborted) {
        this.capsula = null;
        this.poner({ fase: "listo", hecho: 0 });
      } else {
        this.poner({ fase: "falla", mensaje: (error as Error).message });
      }
    } finally {
      hilo?.postMessage({ tipo: "cerrar" } satisfies OrdenISO);
      this.cancelar = null;
    }
  }

  cancelarDescarga(): void {
    this.cancelar?.abort();
  }

  private async bajar(m: ManifiestoLinux, parcial: string, hilo: Worker, senal: AbortSignal): Promise<void> {
    const buzon: AvisoISO[] = [];
    let despertar: (() => void) | null = null;
    const llego = (aviso: AvisoISO) => {
      buzon.push(aviso);
      despertar?.();
    };
    hilo.on("message", llego);
    hilo.on("error", (e: Error) => llego({ tipo: "falla", codigo: "", mensaje: e.message }));
    senal.addEventListener("abort", () => despertar?.());
    const siguiente = async (): Promise<AvisoISO> => {
      while (buzon.length === 0) {
        if (senal.aborted) throw new Cancelada();
        await new Promise<void>((bien) => (despertar = bien));
        despertar = null;
      }
      if (senal.aborted) throw new Cancelada();
      const aviso = buzon.shift()!;
      if (aviso.tipo === "falla") {
        throw new Error(aviso.codigo === "ENOSPC"
          ? t("Se llenó el disco. Libera espacio: la descarga sigue donde se quedó.", "The disk filled up. Free some space: the download continues where it stopped.")
          : aviso.mensaje);
      }
      if (aviso.tipo === "parteDanada") {
        throw new Error(t(`La parte ${aviso.parte + 1} de Andromeda Linux llegó dañada y no la usé. Inténtalo otra vez.`,
          `Part ${aviso.parte + 1} of Andromeda Linux arrived damaged and I didn't use it. Try again.`));
      }
      if (aviso.tipo === "isoDanada") {
        throw new Error(t("La ISO de Andromeda Linux no pasó la revisión, así que no la usé. Inténtalo otra vez.",
          "Andromeda Linux's ISO didn't pass the check, so I didn't use it. Try again."));
      }
      return aviso;
    };

    hilo.postMessage({ tipo: "abrir", ruta: parcial, manifiesto: m } satisfies OrdenISO);
    let aviso = await siguiente();
    while (aviso.tipo === "revisando") {
      this.poner({ hecho: aviso.hecho });
      aviso = await siguiente();
    }
    if (aviso.tipo !== "abierta") throw new Error("orden");
    let { parte, enParte, hecho } = aviso;
    let completa = false;
    let porEscribir = 0;
    const atender = (a: AvisoISO) => {
      if (a.tipo === "escrito") ({ parte, enParte, hecho } = a);
      if (a.tipo === "revisando") hecho = a.hecho;
      if (a.tipo === "completa") completa = true;
      else porEscribir -= 1;
    };
    if (hecho < m.tamano) {
      const libres = espacioLibre(isos);
      const faltan = m.tamano - hecho + HOLGURA;
      if (libres !== null && libres < faltan) {
        throw new Error(t(`Para descargar Andromeda Linux hacen falta ${formato.bytes(faltan)} libres, y hay ${formato.bytes(libres)}.`,
          `Downloading Andromeda Linux needs ${formato.bytes(faltan)} free, and there's ${formato.bytes(libres)}.`));
      }
      this.poner({ fase: "descargando", parte, hecho });
    }

    let mostrado = Date.now();
    let marca = { cuando: mostrado, hecho };
    let intentos = 0;
    while (hecho < m.tamano) {
      const antes = hecho;
      try {
        const respuesta = await this.pedir(this.direccion + encodeURIComponent(m.partes[parte]!.archivo),
          { signal: senal, headers: enParte > 0 ? { Range: `bytes=${enParte}-` } : {} });
        if (respuesta.status !== (enParte > 0 ? 206 : 200) || !respuesta.body) {
          void respuesta.body?.cancel();
          throw new Error(t(`GitHub respondió ${respuesta.status} al descargar la parte ${parte + 1}.`, `GitHub answered ${respuesta.status} while downloading part ${parte + 1}.`));
        }
        const actual = parte;
        const lector = respuesta.body.getReader();
        porEscribir = 0;
        while (parte === actual && hecho < m.tamano) {
          const { value, done } = await leerConPlazo(lector, senal);
          if (done) break;
          hilo.postMessage({ tipo: "datos", bytes: value } satisfies OrdenISO, [value.buffer as ArrayBuffer]);
          porEscribir += 1;
          // Unos cuantos trozos por delante del disco bastan.
          while (porEscribir > 8 || buzon.length > 0) atender(await siguiente());
          const ahora = Date.now();
          if (ahora - mostrado > 300) {
            const segundos = (ahora - marca.cuando) / 1000;
            const porSegundo = segundos > 1 ? (hecho - marca.hecho) / segundos : this.estado.porSegundo;
            if (segundos > 5) marca = { cuando: ahora, hecho };
            mostrado = ahora;
            this.poner({ fase: "descargando", parte, hecho, porSegundo });
          }
        }
        void lector.cancel().catch(() => {});
        while (porEscribir > 0) atender(await siguiente());
        if (hecho > antes) intentos = 0;
        else if (hecho < m.tamano) throw new TypeError("net::ERR_CONNECTION_CLOSED");
      } catch (error) {
        if (senal.aborted) throw new Cancelada();
        // Un corte de red se reintenta solo; sigue desde el último byte escrito.
        if (!(error instanceof TypeError) && !/net::|terminated|aborted/i.test((error as Error).message)) throw error;
        if (hecho > antes) intentos = 0;
        intentos += 1;
        if (intentos > 5) {
          throw new Error(t("Se cortó la descarga de Andromeda Linux. Al intentarlo otra vez, sigue donde se quedó.",
            "Andromeda Linux's download was cut off. Trying again continues where it stopped."));
        }
        this.poner({ porSegundo: 0 });
        await new Promise((bien) => setTimeout(bien, 1500 * intentos));
      }
    }
    this.poner({ fase: "revisando", hecho: m.tamano });
    while (!completa) atender(await siguiente());
  }

  /** Borra las versiones anteriores que ninguna cápsula usa. */
  private borrarAnteriores(actual: string): void {
    const usadas = new Set(this.enUso());
    for (const archivo of fs.readdirSync(isos)) {
      const ruta = path.join(isos, archivo);
      if (archivo.startsWith(PREFIJO) && archivo.endsWith(SUFIJO) && ruta !== actual && !usadas.has(ruta)) fs.rmSync(ruta, { force: true });
    }
  }
}

/** Si en un minuto no llega nada, la conexión se da por muerta. */
async function leerConPlazo(lector: ReadableStreamDefaultReader<Uint8Array>, senal: AbortSignal): Promise<ReadableStreamReadResult<Uint8Array>> {
  let reloj: NodeJS.Timeout | undefined;
  try {
    return await Promise.race([
      lector.read(),
      new Promise<never>((_, mal) => {
        reloj = setTimeout(() => mal(new TypeError("net::ERR_TIMED_OUT")), 60_000);
        senal.addEventListener("abort", () => mal(new Cancelada()), { once: true });
      }),
    ]);
  } finally {
    clearTimeout(reloj);
  }
}

/** Revisa que el manifiesto esté completo y que sus nombres sirvan como nombres de archivo. */
export function revisarManifiesto(dato: unknown): ManifiestoLinux | null {
  const m = dato as ManifiestoLinux;
  const huella = (x: unknown) => typeof x === "string" && /^[0-9a-f]{64}$/i.test(x);
  const nombre = (x: unknown): x is string => typeof x === "string" && /^[\w][\w.+-]*$/.test(x);
  const entero = (x: unknown) => Number.isSafeInteger(x) && (x as number) > 0;
  if (!m || typeof m !== "object" || m.arquitectura !== ARQUITECTURA || !Array.isArray(m.partes) || m.partes.length === 0) return null;
  if (!nombre(m.archivo) || !m.archivo.startsWith(PREFIJO) || !m.archivo.endsWith(SUFIJO) || !huella(m.sha256) || !entero(m.tamano)) return null;
  if (typeof m.version !== "string" || !/^[\w.+-]{1,40}$/.test(m.version)) return null;
  if (!m.partes.every((p) => p && nombre(p.archivo) && huella(p.sha256) && entero(p.tamano))) return null;
  return m.partes.reduce((s, p) => s + p.tamano, 0) === m.tamano ? m : null;
}

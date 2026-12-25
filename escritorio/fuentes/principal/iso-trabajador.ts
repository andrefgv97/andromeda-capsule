// Escribe y revisa la ISO de Andromeda Linux en su propio hilo, para que la app no se trabe con varios GB.
import { createHash, type Hash } from "node:crypto";
import fs from "node:fs";
import { parentPort } from "node:worker_threads";
import type { ManifiestoLinux } from "../comun/tipos.ts";

export type OrdenISO =
  | { tipo: "abrir"; ruta: string; manifiesto: ManifiestoLinux }
  | { tipo: "datos"; bytes: Uint8Array }
  | { tipo: "cerrar" };

export type AvisoISO =
  /** Lo que ya estaba quedó revisado: la descarga sigue desde aquí. */
  | { tipo: "abierta"; parte: number; enParte: number; hecho: number }
  | { tipo: "revisando"; hecho: number }
  | { tipo: "escrito"; parte: number; enParte: number; hecho: number }
  | { tipo: "completa" }
  | { tipo: "parteDanada"; parte: number }
  | { tipo: "isoDanada" }
  | { tipo: "falla"; codigo: string; mensaje: string };

/**
 * Junta la ISO parte por parte. La huella de cada parte se revisa al completarse; si no coincide, el archivo vuelve al
 * final de la última parte buena. Lo que quede a medias se conserva: la siguiente vez se revisa y se sigue de ahí.
 */
export class ArmadorISO {
  parte = 0;
  enParte = 0;
  hecho = 0;
  private total: Hash = createHash("sha256");
  /** La huella total hasta el inicio de la parte actual, por si hay que repetirla. */
  private totalBuena: Hash = this.total.copy();
  private deParte: Hash = createHash("sha256");
  private fd = -1;

  constructor(private readonly ruta: string, private readonly m: ManifiestoLinux) {}

  /** Revisa lo que ya estaba descargado y lo recorta donde deja de servir. */
  abrir(avisar: (hecho: number) => void): void {
    // Sin truncar al abrir y sin seguir un enlace puesto en su lugar.
    const { O_RDWR, O_CREAT, O_NOFOLLOW = 0 } = fs.constants;
    this.fd = fs.openSync(this.ruta, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600);
    const tamano = Math.min(fs.fstatSync(this.fd).size, this.m.tamano);
    const bloque = Buffer.allocUnsafe(4 << 20);
    let ultimo = 0;
    while (this.hecho < tamano) {
      const n = fs.readSync(this.fd, bloque, 0, Math.min(bloque.length, tamano - this.hecho, this.faltaEnParte()), this.hecho);
      if (n === 0) break;
      if (!this.sumar(bloque.subarray(0, n))) break;
      if (this.hecho - ultimo > 64 << 20) {
        ultimo = this.hecho;
        avisar(this.hecho);
      }
    }
    fs.ftruncateSync(this.fd, this.hecho);
  }

  private faltaEnParte(): number {
    return (this.m.partes[this.parte]?.tamano ?? 0) - this.enParte;
  }

  get completa(): boolean {
    return this.parte >= this.m.partes.length;
  }

  /** Suma bytes de la parte actual a las huellas. Devuelve false si la parte se completó y no coincide. */
  private sumar(bytes: Uint8Array): boolean {
    this.total.update(bytes);
    this.deParte.update(bytes);
    this.enParte += bytes.length;
    this.hecho += bytes.length;
    if (this.faltaEnParte() > 0) return true;
    const buena = this.deParte.digest("hex") === this.m.partes[this.parte]!.sha256.toLowerCase();
    this.deParte = createHash("sha256");
    if (buena) {
      this.parte += 1;
      this.totalBuena = this.total.copy();
    } else {
      this.hecho -= this.enParte;
      this.total = this.totalBuena.copy();
    }
    this.enParte = 0;
    return buena;
  }

  /** Agrega lo que llegó de la red. Devuelve false si la parte llegó dañada (y ya se descartó). */
  agregar(bytes: Uint8Array): boolean {
    let resto = bytes;
    while (resto.length > 0 && !this.completa) {
      const ahora = resto.subarray(0, this.faltaEnParte());
      let escrito = 0;
      while (escrito < ahora.length) escrito += fs.writeSync(this.fd, ahora, escrito, ahora.length - escrito, this.hecho + escrito);
      resto = resto.subarray(ahora.length);
      if (!this.sumar(ahora)) {
        fs.ftruncateSync(this.fd, this.hecho);
        return false;
      }
    }
    return true;
  }

  /** Con todas las partes, la ISO entera tiene que dar la huella del manifiesto. */
  terminar(): boolean {
    fs.fsyncSync(this.fd);
    const buena = this.total.copy().digest("hex") === this.m.sha256.toLowerCase();
    this.cerrar();
    if (!buena) fs.rmSync(this.ruta, { force: true });
    return buena;
  }

  cerrar(): void {
    if (this.fd >= 0) fs.closeSync(this.fd);
    this.fd = -1;
  }
}

const puerto = parentPort;
if (puerto) {
  let armador: ArmadorISO | null = null;
  const decir = (aviso: AvisoISO) => puerto.postMessage(aviso);
  puerto.on("message", (orden: OrdenISO) => {
    try {
      if (orden.tipo === "abrir") {
        armador = new ArmadorISO(orden.ruta, orden.manifiesto);
        armador.abrir((hecho) => decir({ tipo: "revisando", hecho }));
        decir({ tipo: "abierta", parte: armador.parte, enParte: armador.enParte, hecho: armador.hecho });
        if (armador.completa) decir({ tipo: armador.terminar() ? "completa" : "isoDanada" });
      } else if (orden.tipo === "datos" && armador) {
        const parte = armador.parte;
        if (!armador.agregar(orden.bytes)) {
          decir({ tipo: "parteDanada", parte });
        } else if (armador.completa) {
          decir({ tipo: "revisando", hecho: armador.hecho });
          decir({ tipo: armador.terminar() ? "completa" : "isoDanada" });
        } else {
          decir({ tipo: "escrito", parte: armador.parte, enParte: armador.enParte, hecho: armador.hecho });
        }
      } else if (orden.tipo === "cerrar") {
        armador?.cerrar();
        puerto.close();
      }
    } catch (error) {
      decir({ tipo: "falla", codigo: (error as NodeJS.ErrnoException).code ?? "", mensaje: (error as Error).message });
    }
  });
}

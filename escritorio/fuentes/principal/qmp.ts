import { EventEmitter } from "node:events";
import type { Readable, Writable } from "node:stream";

interface Orden {
  id: number;
  texto: string;
  bien: (valor: unknown) => void;
  mal: (error: Error) => void;
}

export class ErrorQMP extends Error {
  readonly clase: string;
  constructor(clase: string, mensaje: string) {
    super(mensaje);
    this.clase = clase;
  }
}

/**
 * Habla con QEMU por su protocolo de control (QMP): una línea de JSON por mensaje.
 *
 * Las órdenes van de una en una: en Windows, mientras QEMU atiende una, tira lo que le llega por su entrada, y la
 * siguiente se perdería.
 */
export class QMP extends EventEmitter<{ evento: [string, Record<string, unknown>]; cerrado: [] }> {
  private resto = "";
  private siguiente = 1;
  private readonly fila: Orden[] = [];
  private enCurso: Orden | null = null;
  private readonly salida: Writable;
  private cerrado = false;
  /** Se cumple cuando QEMU saludó y ya acepta órdenes. */
  readonly listo: Promise<void>;
  private alSaludar!: () => void;
  private alFallar!: (error: Error) => void;

  constructor(entrada: Readable, salida: Writable) {
    super();
    this.salida = salida;
    this.listo = new Promise((bien, mal) => {
      this.alSaludar = bien;
      this.alFallar = mal;
    });
    // Si nadie la espera, un cierre antes del saludo no debe tumbar la app.
    this.listo.catch(() => {});
    entrada.setEncoding("utf8");
    entrada.on("data", (texto: string) => this.recibir(texto));
    entrada.on("close", () => this.cerrar());
    entrada.on("end", () => this.cerrar());
    entrada.on("error", () => this.cerrar());
    salida.on("error", () => this.cerrar());
  }

  private recibir(texto: string): void {
    this.resto += texto;
    let fin = this.resto.indexOf("\n");
    while (fin >= 0) {
      const linea = this.resto.slice(0, fin).trim();
      this.resto = this.resto.slice(fin + 1);
      if (linea) this.atender(linea);
      fin = this.resto.indexOf("\n");
    }
  }

  private atender(linea: string): void {
    let mensaje: Record<string, unknown>;
    try {
      mensaje = JSON.parse(linea) as Record<string, unknown>;
    } catch {
      return;
    }
    if ("QMP" in mensaje) {
      this.pedir("qmp_capabilities").then(() => this.alSaludar(), this.alFallar);
    } else if (typeof mensaje.event === "string") {
      this.emit("evento", mensaje.event, (mensaje.data ?? {}) as Record<string, unknown>);
    } else if (this.enCurso && (mensaje.id === this.enCurso.id || "error" in mensaje)) {
      const orden = this.enCurso;
      this.enCurso = null;
      if ("return" in mensaje) {
        orden.bien(mensaje.return);
      } else {
        const error = (mensaje.error ?? {}) as { class?: string; desc?: string };
        orden.mal(new ErrorQMP(error.class ?? "GenericError", error.desc ?? "QMP"));
      }
      this.seguir();
    }
  }

  private seguir(): void {
    if (this.enCurso || this.cerrado) return;
    this.enCurso = this.fila.shift() ?? null;
    if (this.enCurso) this.salida.write(this.enCurso.texto);
  }

  pedir<T = unknown>(execute: string, datos?: Record<string, unknown>): Promise<T> {
    if (this.cerrado) return Promise.reject(new ErrorQMP("Closed", "QEMU se cerró"));
    const id = this.siguiente++;
    return new Promise<T>((bien, mal) => {
      const texto = `${JSON.stringify(datos ? { execute, arguments: datos, id } : { execute, id })}\n`;
      this.fila.push({ id, texto, bien: bien as (valor: unknown) => void, mal });
      this.seguir();
    });
  }

  private cerrar(): void {
    if (this.cerrado) return;
    this.cerrado = true;
    const error = new ErrorQMP("Closed", "QEMU se cerró");
    const pendientes = this.enCurso ? [this.enCurso, ...this.fila] : [...this.fila];
    this.enCurso = null;
    this.fila.length = 0;
    for (const orden of pendientes) orden.mal(error);
    this.alFallar(error);
    this.emit("cerrado");
  }
}

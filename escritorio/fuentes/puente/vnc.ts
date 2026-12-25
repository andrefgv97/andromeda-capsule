import { createCipheriv } from "node:crypto";

/** La respuesta al reto de VNC: cada mitad cifrada con DES, con los bits de cada byte de la clave al revés. */
export function respuestaVNC(clave: string, reto: Uint8Array): Buffer {
  const llave = Buffer.alloc(8);
  for (let i = 0; i < 8; i++) {
    let letra = clave.charCodeAt(i) || 0;
    for (let j = 0; j < 8; j++) {
      llave[i] = ((llave[i]! << 1) | (letra & 1)) & 0xff;
      letra >>= 1;
    }
  }
  // Triple DES con tres veces la misma llave es DES, que solo ya no lo traen todas las versiones de OpenSSL.
  const triple = Buffer.concat([llave, llave, llave]);
  return Buffer.concat([0, 8].map((desde) => {
    const cifra = createCipheriv("des-ede3-cbc", triple, Buffer.alloc(8));
    cifra.setAutoPadding(false);
    return Buffer.concat([cifra.update(reto.subarray(desde, desde + 8)), cifra.final()]);
  }));
}

/**
 * El saludo de VNC (RFB 3.8) hasta que QEMU acepta la conexión. `recibir` devuelve los bytes que sobraron cuando
 * terminó, o null si todavía falta.
 */
export class Saludo {
  private guardado = Buffer.alloc(0);
  private paso: "version" | "tipos" | "reto" | "resultado" = "version";

  constructor(private readonly clave: string | null, private readonly enviar: (bytes: Uint8Array) => void) {}

  recibir(bytes: Uint8Array): Buffer | null {
    this.guardado = Buffer.concat([this.guardado, bytes]);
    for (;;) {
      const b = this.guardado;
      if (this.paso === "version") {
        if (b.length < 12) return null;
        if (!b.subarray(0, 12).toString("latin1").startsWith("RFB 003.")) throw new Error("No es un servidor VNC");
        this.enviar(Buffer.from("RFB 003.008\n", "latin1"));
        this.pasar(12, "tipos");
      } else if (this.paso === "tipos") {
        if (b.length < 1 || b.length < 1 + b[0]!) return null;
        const tipos = [...b.subarray(1, 1 + b[0]!)];
        const tipo = this.clave ? 2 : 1;
        if (!tipos.includes(tipo)) throw new Error(`QEMU ofrece otra seguridad: ${tipos.join(", ")}`);
        this.enviar(Buffer.from([tipo]));
        this.pasar(1 + b[0]!, this.clave ? "reto" : "resultado");
      } else if (this.paso === "reto") {
        if (b.length < 16) return null;
        this.enviar(respuestaVNC(this.clave!, b.subarray(0, 16)));
        this.pasar(16, "resultado");
      } else {
        if (b.length < 4) return null;
        if (b.readUInt32BE(0) !== 0) throw new Error("QEMU no aceptó la clave de la pantalla");
        return b.subarray(4);
      }
    }
  }

  private pasar(usados: number, paso: Saludo["paso"]): void {
    this.guardado = this.guardado.subarray(usados);
    this.paso = paso;
  }
}

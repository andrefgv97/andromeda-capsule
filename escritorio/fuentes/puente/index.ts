// El proceso que lleva la pantalla de cada cápsula de QEMU a la ventana. Va aparte del principal para que los cientos
// de MB por segundo de una pantalla en movimiento no estorben a los menús, los diálogos ni el teclado.
import type { MessagePortMain } from "electron";
import net from "node:net";
import type { PuertaPantalla } from "../principal/mision.ts";
import { Saludo } from "./vnc.ts";

const TROZO = 256 * 1024;

process.parentPort.on("message", (mensaje) => {
  const [puerto] = mensaje.ports;
  if (puerto) conectar(mensaje.data as PuertaPantalla, puerto);
});

function conectar(puerta: PuertaPantalla, puerto: MessagePortMain): void {
  let saludo: Saludo | null = null;
  let cerrado = false;
  const cerrar = (motivo: string) => {
    if (cerrado) return;
    cerrado = true;
    puerto.postMessage({ cerrado: motivo });
    setTimeout(() => puerto.close(), 50);
    socket.destroy();
  };
  const recibir = (bytes: Uint8Array) => {
    if (saludo) {
      let sobra: Buffer | null = null;
      try {
        sobra = saludo.recibir(bytes);
      } catch (error) {
        cerrar((error as Error).message);
        return;
      }
      if (sobra === null) return;
      saludo = null;
      puerto.postMessage({ lista: true });
      puerto.start();
      if (sobra.length > 0) mandar(sobra);
      return;
    }
    mandar(bytes);
  };
  // Un mensaje copia el bloque de memoria entero: si solo se llenó una parte, se recorta antes.
  const mandar = (bytes: Uint8Array) => {
    puerto.postMessage(bytes.byteLength === bytes.buffer.byteLength ? bytes : new Uint8Array(bytes));
  };
  const socket = net.connect({
    ...(puerta.ruta ? { path: puerta.ruta } : { host: "127.0.0.1", port: puerta.puerto }),
    onread: {
      buffer: () => new Uint8Array(TROZO),
      callback: (n, bloque) => {
        recibir((bloque as Uint8Array).subarray(0, n));
        return true;
      },
    },
  } as net.NetConnectOpts);
  saludo = new Saludo(puerta.clave, (bytes) => socket.write(bytes));
  socket.setNoDelay(true);
  socket.on("error", (error) => cerrar(error.message));
  socket.on("close", () => cerrar(""));
  puerto.on("message", ({ data }) => {
    if (data instanceof Uint8Array) socket.write(data);
  });
  puerto.on("close", () => {
    cerrado = true;
    socket.destroy();
  });
}

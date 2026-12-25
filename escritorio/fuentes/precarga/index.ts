// Lo único del sistema que la interfaz puede tocar: pedir acciones por su nombre y recibir el estado.
import { contextBridge, ipcRenderer, webUtils } from "electron";
import type { Accion, Estado, Puente } from "../comun/tipos.ts";

const puente: Puente = {
  pedir: async (accion: Accion, ...datos: unknown[]) => {
    const respuesta = (await ipcRenderer.invoke("accion", accion, datos)) as { valor?: unknown; falla?: string };
    if (respuesta.falla !== undefined) throw new Error(respuesta.falla);
    return respuesta.valor as never;
  },
  alCambiar: (avisar) => {
    ipcRenderer.on("estado", (_, estado: Estado) => avisar(estado));
  },
  alFallar: (avisar) => {
    ipcRenderer.on("falla", (_, mensaje: string) => avisar(mensaje));
  },
  alSonar: (avisar) => {
    ipcRenderer.on("sonido", (_, sonido: string) => avisar(sonido));
  },
  pedirPantalla: (id, clave) => ipcRenderer.send("pantalla", id, clave),
  arrastrarCarga: (id, nombre) => ipcRenderer.send("arrastrar", id, nombre),
  rutaDe: (archivo) => webUtils.getPathForFile(archivo),
  colorVentana: (fondo, simbolos, oscuro) => ipcRenderer.send("colorVentana", fondo, simbolos, oscuro),
};

contextBridge.exposeInMainWorld("andromeda", puente);

// Los puertos no pasan por el puente: llegan a la página como un mensaje de la propia ventana.
ipcRenderer.on("pantalla", (evento, clave: number) => {
  window.postMessage({ andromedaPantalla: clave }, window.location.origin, evento.ports as unknown as Transferable[]);
});

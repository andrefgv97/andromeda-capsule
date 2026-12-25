import { app } from "electron";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

export const enWindows = process.platform === "win32";

function carpetaDeDatos(): string {
  // Las pruebas usan su propia carpeta.
  if (process.env.ANDROMEDA_CAPSULE_DATOS) return path.resolve(process.env.ANDROMEDA_CAPSULE_DATOS);
  if (enWindows) {
    return path.join(process.env.LOCALAPPDATA ?? path.join(os.homedir(), "AppData", "Local"), "Andromeda Capsule");
  }
  const xdg = process.env.XDG_DATA_HOME;
  return path.join(xdg && path.isAbsolute(xdg) ? xdg : path.join(os.homedir(), ".local", "share"), "andromeda-capsule");
}

/** Dónde guarda la app sus cosas. Cada cápsula vive en Capsulas/<id>.capsula, o en otro disco con un <id>.enlace aquí. */
export const datos = carpetaDeDatos();
export const capsulas = path.join(datos, "Capsulas");
export const isos = path.join(datos, "ISOs");
export const registros = path.join(datos, "Registros");
export const archivoAjustes = path.join(datos, "ajustes.json");
export const marcaArranque = path.join(datos, "arranque-en-curso");

export function prepararCarpetas(): void {
  for (const carpeta of [datos, capsulas, isos, registros]) fs.mkdirSync(carpeta, { recursive: true });
}

let ejecucion: string | null = null;

/** Carpeta privada para los sockets de las cápsulas en órbita (solo Linux). Su ruta tiene que ser corta. */
export function carpetaEjecucion(): string {
  if (ejecucion) return ejecucion;
  const base = process.env.XDG_RUNTIME_DIR;
  if (base && fs.existsSync(base)) {
    ejecucion = path.join(base, "andromeda-capsule");
    fs.mkdirSync(ejecucion, { recursive: true, mode: 0o700 });
  } else {
    ejecucion = fs.mkdtempSync(path.join(os.tmpdir(), "capsula-"));
  }
  return ejecucion;
}

/** Los recursos de la app: junto al paquete instalado, o en la carpeta del proyecto al desarrollar. */
export function recurso(...partes: string[]): string {
  return app.isPackaged ? path.join(process.resourcesPath, ...partes) : path.join(app.getAppPath(), "recursos", ...partes);
}

/** Escribe un archivo de golpe: o queda el nuevo completo, o queda el anterior. */
export function escribirEntero(ruta: string, contenido: string): void {
  const temporal = `${ruta}.${process.pid}.tmp`;
  const fd = fs.openSync(temporal, "w");
  try {
    fs.writeFileSync(fd, contenido);
    fs.fsyncSync(fd);
  } finally {
    fs.closeSync(fd);
  }
  fs.renameSync(temporal, ruta);
}

export function leerJSON<T>(ruta: string): T | null {
  try {
    return JSON.parse(fs.readFileSync(ruta, "utf8")) as T;
  } catch {
    return null;
  }
}

/** Un nombre que se pueda usar como nombre de archivo en Windows y en Linux. */
export function nombreDeArchivo(texto: string): string {
  const limpio = texto
    .replace(/[<>:"/\\|?*\u0000-\u001f]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .replace(/[. ]+$/, "")
    .slice(0, 80);
  if (!limpio || /^(con|prn|aux|nul|com\d|lpt\d)$/i.test(limpio)) return "Capsula";
  return limpio;
}

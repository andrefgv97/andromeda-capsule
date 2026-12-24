import { execFile } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { promisify } from "node:util";
import type { ConfigCapsula, RevisionDestino } from "../comun/tipos.ts";
import * as formato from "../comun/formato.ts";
import { t } from "./idioma.ts";
import { capsulas, enWindows, escribirEntero, leerJSON, nombreDeArchivo } from "./rutas.ts";

/** Lo que la app guarda de una cápsula que vive en otro disco: dónde está y su última configuración conocida. */
export interface Enlace {
  ruta: string;
  config: ConfigCapsula;
}

export const rutaEnlace = (id: string) => path.join(capsulas, `${id}.enlace`);

export function escribirEnlace(enlace: Enlace): void {
  escribirEntero(rutaEnlace(enlace.config.id), JSON.stringify(enlace, null, 2));
}

export function leerEnlace(archivo: string): Enlace | null {
  const enlace = leerJSON<Enlace>(archivo);
  return enlace && typeof enlace.ruta === "string" && enlace.config ? enlace : null;
}

/** El punto donde está montado el disco de una ruta (o la letra de la unidad, en Windows). */
export function raizDelDisco(ruta: string): string {
  if (enWindows) return path.parse(ruta).root;
  let carpeta = existente(ruta);
  const { dev } = fs.statSync(carpeta);
  for (;;) {
    const arriba = path.dirname(carpeta);
    if (arriba === carpeta || fs.statSync(arriba).dev !== dev) return carpeta;
    carpeta = arriba;
  }
}

/** La carpeta más cercana que sí existe, subiendo desde una ruta. */
export function existente(ruta: string): string {
  let actual = path.resolve(ruta);
  while (!fs.existsSync(actual)) {
    const arriba = path.dirname(actual);
    if (arriba === actual) break;
    actual = arriba;
  }
  return actual;
}

/** Cómo llamar al lugar donde vive una cápsula de otro disco: el nombre de su disco o, si no hay, su carpeta. */
export function nombreDelLugar(ruta: string): string {
  const raiz = path.parse(path.resolve(ruta)).root;
  if (enWindows) return raiz.replace(/\\$/, "") || raiz;
  // En Linux los discos externos se montan en /run/media/<persona>/<nombre>, /media/<persona>/<nombre> o /mnt/<nombre>.
  const montado = /^(?:\/run\/media\/[^/]+|\/media\/[^/]+|\/media|\/mnt)\/([^/]+)/.exec(path.resolve(ruta));
  return montado?.[1] ?? path.basename(path.dirname(path.resolve(ruta)));
}

export function espacioLibre(ruta: string): number | null {
  try {
    const datos = fs.statfsSync(existente(ruta));
    return datos.bavail * datos.bsize;
  } catch {
    return null;
  }
}

async function sistemaDeArchivos(ruta: string): Promise<string> {
  try {
    if (enWindows) {
      const letra = path.parse(path.resolve(ruta)).root[0];
      const { stdout } = await promisify(execFile)("powershell.exe",
        ["-NoProfile", "-NonInteractive", "-Command", `(Get-Volume -DriveLetter ${letra}).FileSystemType`], { windowsHide: true, timeout: 8000 });
      return stdout.trim().toLowerCase();
    }
    const { stdout } = await promisify(execFile)("stat", ["-f", "-c", "%T", existente(ruta)], { timeout: 4000 });
    return stdout.trim().toLowerCase();
  } catch {
    return "";
  }
}

/** Revisa si una cápsula cabe y funciona bien donde se va a guardar. */
export async function revisarDestino(carpeta: string | null, discoGB: number): Promise<RevisionDestino> {
  const donde = carpeta ?? capsulas;
  const revision: RevisionDestino = {
    nombre: carpeta ? nombreDelLugar(path.join(carpeta, "x")) : t("Esta computadora", "This computer"),
    libres: espacioLibre(donde),
    avisos: [],
    error: null,
  };
  if (carpeta) {
    try {
      fs.accessSync(carpeta, fs.constants.W_OK);
    } catch {
      revision.error = t("La app no puede escribir en esa carpeta.", "The app can't write to that folder.");
      return revision;
    }
  }
  if (revision.libres !== null) {
    if (revision.libres < 2e9) {
      revision.error = t(`Quedan ${formato.bytes(revision.libres)} libres: no alcanza para una cápsula.`,
        `Only ${formato.bytes(revision.libres)} free: not enough for a capsule.`);
    } else if (revision.libres < discoGB * 1024 ** 3) {
      revision.avisos.push(t(`Quedan ${formato.bytes(revision.libres)} libres: la cápsula funciona, pero no podrá llenar sus ${discoGB} GB.`,
        `${formato.bytes(revision.libres)} free: the capsule works, but it won't be able to fill its ${discoGB} GB.`));
    }
  }
  const sistema = await sistemaDeArchivos(donde);
  if (/^(msdos|vfat|fat|fat32)$/.test(sistema)) {
    revision.error = t("Ese disco tiene formato FAT, que no admite archivos de más de 4 GB. Usa uno con NTFS, exFAT, ext4 o Btrfs.",
      "That disk is FAT-formatted, which can't hold files over 4 GB. Use one with NTFS, exFAT, ext4 or Btrfs.");
  }
  return revision;
}

/** Una carpeta «<nombre>.capsula» que no exista todavía. */
export function paqueteLibre(nombre: string, carpeta: string): string {
  const base = nombreDeArchivo(nombre);
  for (let i = 1; ; i++) {
    const ruta = path.join(carpeta, `${base}${i === 1 ? "" : ` ${i}`}.capsula`);
    if (!fs.existsSync(ruta)) return ruta;
  }
}

/** Núcleos de verdad, sin contar los hilos que comparten núcleo. */
export function nucleosFisicos(): number {
  const hilos = os.availableParallelism();
  if (enWindows) return hilos;
  try {
    const bloques = fs.readFileSync("/proc/cpuinfo", "utf8").split("\n\n");
    const nucleos = new Set(
      bloques.map((b) => [/^physical id\s*:\s*(\d+)/m.exec(b)?.[1], /^core id\s*:\s*(\d+)/m.exec(b)?.[1]])
        .filter((x) => x[1] !== undefined).map((x) => x.join(":")));
    return nucleos.size > 0 ? Math.min(nucleos.size, hilos) : hilos;
  } catch {
    return hilos;
  }
}

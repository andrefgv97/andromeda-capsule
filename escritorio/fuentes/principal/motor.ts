import { app } from "electron";
import { spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import type { Sistema } from "../comun/tipos.ts";
import { Falla, t } from "./idioma.ts";
import { enWindows } from "./rutas.ts";

/** El motor QEMU que viene dentro de la app (se arma con escritorio/motor). */
export interface RutasMotor {
  carpeta: string;
  qemu: string;
  imagen: string;
  tpm: string | null;
  datos: string;
  /** El firmware UEFI de cada sistema: el de Windows 11 admite Arranque seguro, que su instalador exige. */
  firmware: Record<Sistema, { codigo: string; variables: string }>;
}

let guardado: RutasMotor | null = null;

export function motor(): RutasMotor {
  if (guardado) return guardado;
  const carpeta = process.env.ANDROMEDA_CAPSULE_MOTOR
    ? path.resolve(process.env.ANDROMEDA_CAPSULE_MOTOR)
    : app.isPackaged
      ? path.join(process.resourcesPath, "motor")
      : path.join(app.getAppPath(), "motor-listo", "motor");
  const exe = enWindows ? ".exe" : "";
  const bin = enWindows ? carpeta : path.join(carpeta, "bin");
  const tpm = path.join(bin, `swtpm${exe}`);
  const firmware = (cual: string) => ({
    codigo: path.join(carpeta, "firmware", `ovmf-${cual}-codigo.fd`),
    variables: path.join(carpeta, "firmware", `ovmf-${cual}-variables.fd`),
  });
  const rutas: RutasMotor = {
    carpeta,
    qemu: path.join(bin, `qemu-system-x86_64${exe}`),
    imagen: path.join(bin, `qemu-img${exe}`),
    tpm: fs.existsSync(tpm) ? tpm : null,
    datos: enWindows ? path.join(carpeta, "datos") : path.join(carpeta, "share", "qemu"),
    firmware: { linux: firmware("linux"), windows: firmware("windows11") },
  };
  if (!fs.existsSync(rutas.qemu)) {
    throw new Falla(t("A la app le falta su motor QEMU. Vuelve a instalarla.", "The app is missing its QEMU engine. Reinstall it."));
  }
  guardado = rutas;
  return rutas;
}

/** El entorno para los programas del motor: sin las bibliotecas que el AppImage pone por delante de las suyas. */
export function entornoMotor(): NodeJS.ProcessEnv {
  const entorno = { ...process.env };
  const appdir = entorno.APPDIR;
  if (appdir && entorno.LD_LIBRARY_PATH) {
    const limpia = entorno.LD_LIBRARY_PATH.split(":").filter((x) => x && !x.startsWith(appdir));
    if (limpia.length > 0) entorno.LD_LIBRARY_PATH = limpia.join(":");
    else delete entorno.LD_LIBRARY_PATH;
  }
  delete entorno.LD_PRELOAD;
  if (!enWindows) entorno.QEMU_MODULE_DIR = path.join(motor().carpeta, "lib", "qemu");
  return entorno;
}

/** Corre qemu-img y devuelve lo que escribió. */
export function qemuImg(...datos: string[]): Promise<string> {
  return new Promise((bien, mal) => {
    const proceso = spawn(motor().imagen, datos, { env: entornoMotor(), windowsHide: true, stdio: ["ignore", "pipe", "pipe"] });
    let salida = "";
    let error = "";
    proceso.stdout.setEncoding("utf8").on("data", (x: string) => (salida += x));
    proceso.stderr.setEncoding("utf8").on("data", (x: string) => (error += x));
    proceso.on("error", mal);
    proceso.on("close", (codigo) => {
      if (codigo === 0) bien(salida);
      else mal(new Falla(error.trim().split("\n").pop() || `qemu-img: ${codigo}`));
    });
  });
}

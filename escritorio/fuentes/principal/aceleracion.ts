import { execFile, spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { promisify } from "node:util";
import type { Aceleracion } from "../comun/tipos.ts";
import { t } from "./idioma.ts";
import { entornoMotor, motor } from "./motor.ts";
import { QMP } from "./qmp.ts";
import { enWindows } from "./rutas.ts";

export interface Computadora {
  aceleracion: Aceleracion;
  /** Núcleos de verdad, si se pudieron contar (Windows). */
  nucleos: number | null;
}

/** Enciende un QEMU mínimo con el hipervisor del sistema y lo apaga: la única prueba que no engaña. */
function probar(acelerador: "kvm" | "whpx"): Promise<string | null> {
  return new Promise((bien) => {
    let texto = "";
    const proceso = spawn(motor().qemu,
      ["-L", motor().datos, "-nodefaults", "-no-user-config", "-machine", "q35", "-accel", acelerador, "-cpu", "host", "-m", "64", "-display", "none", "-S",
        "-chardev", "stdio,id=control,signal=off", "-object", "monitor-qmp,id=mando,chardev=control"],
      { env: entornoMotor(), windowsHide: true, stdio: ["pipe", "pipe", "pipe"] });
    const plazo = setTimeout(() => proceso.kill("SIGKILL"), 20_000);
    proceso.stderr.setEncoding("utf8").on("data", (x: string) => (texto += x));
    proceso.on("error", (e) => bien(e.message));
    proceso.on("close", (codigo) => {
      clearTimeout(plazo);
      bien(codigo === 0 ? null : texto.trim() || `QEMU: ${codigo}`);
    });
    const qmp = new QMP(proceso.stdout, proceso.stdin);
    qmp.listo.then(() => qmp.pedir("quit")).catch(() => {});
  });
}

export async function revisarAceleracion(): Promise<Computadora> {
  return enWindows ? enLaDeWindows() : { aceleracion: await enLaDeLinux(), nucleos: null };
}

async function enLaDeLinux(): Promise<Aceleracion> {
  const falta = (causa: "sinPermiso" | "apagada" | "sinFuncion" | "desconocida", detalle = ""): Aceleracion => ({ tipo: "falta", causa, detalle });
  if (!fs.existsSync("/dev/kvm")) {
    let tiene = false;
    try {
      tiene = /\b(vmx|svm)\b/.test(fs.readFileSync("/proc/cpuinfo", "utf8"));
    } catch {
      tiene = false;
    }
    // Con la función en el procesador pero sin /dev/kvm, falta el módulo; sin ella, está apagada en el BIOS (o no existe).
    return falta(tiene ? "sinFuncion" : "apagada");
  }
  try {
    fs.accessSync("/dev/kvm", fs.constants.R_OK | fs.constants.W_OK);
  } catch {
    return falta("sinPermiso");
  }
  const error = await probar("kvm");
  if (error === null) return { tipo: "lista", motor: "KVM" };
  return falta(/disabled by bios|not supported|No such device|Operation not supported/i.test(error) ? "apagada" : "desconocida", error);
}

/** Lo que Windows cuenta de su procesador y de sus funciones, sin pedir permisos de administrador. */
const CONSULTA = `
$ErrorActionPreference = 'SilentlyContinue'
$p = @(Get-CimInstance Win32_Processor)
$f = Get-CimInstance Win32_OptionalFeature -Filter "Name='HypervisorPlatform'"
[pscustomobject]@{
  nucleos = ($p | Measure-Object NumberOfCores -Sum).Sum
  firmware = [bool]$p[0].VirtualizationFirmwareEnabled
  hipervisor = [bool](Get-CimInstance Win32_ComputerSystem).HypervisorPresent
  funcion = [int]$f.InstallState
} | ConvertTo-Json -Compress`;

export const powershell = path.join(process.env.SystemRoot ?? "C:\\Windows", "System32", "WindowsPowerShell", "v1.0", "powershell.exe");

async function enLaDeWindows(): Promise<Computadora> {
  const [error, datos] = await Promise.all([
    probar("whpx"),
    promisify(execFile)(powershell, ["-NoProfile", "-NonInteractive", "-Command", CONSULTA], { windowsHide: true, timeout: 30_000 })
      .then(({ stdout }) => JSON.parse(stdout) as { nucleos: number; firmware: boolean; hipervisor: boolean; funcion: number })
      .catch(() => null),
  ]);
  const nucleos = datos?.nucleos || null;
  if (error === null) return { aceleracion: { tipo: "lista", motor: "Windows Hypervisor Platform" }, nucleos };
  let causa: "apagada" | "sinFuncion" | "reiniciar" | "desconocida" = "desconocida";
  // 1: activada; 2: desactivada. Con el hipervisor en marcha, Windows ya no informa bien del firmware.
  if (datos && !datos.firmware && !datos.hipervisor) causa = "apagada";
  else if (datos?.funcion === 2) causa = "sinFuncion";
  else if (datos?.funcion === 1 && !datos.hipervisor) causa = "reiniciar";
  return { aceleracion: { tipo: "falta", causa, detalle: error }, nucleos };
}

/**
 * Activa la «Plataforma del hipervisor de Windows». Windows pide permiso con su propia ventana y hace falta reiniciar.
 * Devuelve null si quedó activada o un mensaje si no se pudo.
 */
export async function activarHipervisor(): Promise<string | null> {
  const guion = `
try {
  $d = Start-Process -FilePath "$env:SystemRoot\\System32\\dism.exe" -Verb RunAs -WindowStyle Hidden -Wait -PassThru -ArgumentList '/online','/enable-feature','/featurename:HypervisorPlatform','/all','/norestart'
  exit $d.ExitCode
} catch { exit 1223 }`;
  const codigo = await new Promise<number>((bien) => {
    const proceso = spawn(powershell, ["-NoProfile", "-NonInteractive", "-Command", guion], { windowsHide: true, stdio: "ignore" });
    proceso.on("error", () => bien(-1));
    proceso.on("close", (x) => bien(x ?? -1));
  });
  // 3010: listo, pero falta reiniciar.
  if (codigo === 0 || codigo === 3010) return null;
  if (codigo === 1223) return t("Windows no recibió el permiso, así que no cambié nada.", "Windows didn't get permission, so nothing changed.");
  return t(`Windows no pudo activar la función (código ${codigo}). Hazlo a mano en «Activar o desactivar las características de Windows» → Plataforma del hipervisor de Windows.`,
    `Windows couldn't turn the feature on (code ${codigo}). Do it by hand in “Turn Windows features on or off” → Windows Hypervisor Platform.`);
}

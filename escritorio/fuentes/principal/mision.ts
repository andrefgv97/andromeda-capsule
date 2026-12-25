import { type ChildProcess, spawn } from "node:child_process";
import { randomBytes } from "node:crypto";
import { EventEmitter } from "node:events";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { setTimeout as esperar } from "node:timers/promises";
import type { ConfigCapsula, EstadoMision, Presion } from "../comun/tipos.ts";
import { argumentos, type Entorno } from "./argumentos.ts";
import { Falla, t } from "./idioma.ts";
import { entornoMotor, motor } from "./motor.ts";
import { QMP } from "./qmp.ts";
import { carpetaEjecucion, enWindows, escribirEntero, leerJSON, registros } from "./rutas.ts";

/** Cómo llegar a la pantalla de una cápsula en órbita. */
export interface PuertaPantalla {
  ruta: string | null;
  puerto: number;
  clave: string | null;
}

/** Lo que se anota junto a la memoria guardada: el motor que la guardó y la ISO que tenía puesta. */
interface Suspension {
  motor: string;
  iso: string | null;
}

export const archivoMemoria = (carpeta: string) => path.join(carpeta, "memoria.bin");
export const archivoSuspension = (carpeta: string) => path.join(carpeta, "memoria.json");
const versionMotor = () => leerJSON<{ version: string }>(path.join(motor().carpeta, "motor.json"))?.version ?? "?";

export function estaSuspendida(carpeta: string): boolean {
  return fs.existsSync(archivoMemoria(carpeta)) && fs.existsSync(archivoSuspension(carpeta));
}

export function descartarMemoria(carpeta: string): void {
  fs.rmSync(archivoSuspension(carpeta), { force: true });
  fs.rmSync(archivoMemoria(carpeta), { force: true });
}

const MIB = 1024 * 1024;

/** Por dónde suena la cápsula. En Linux, por PipeWire o PulseAudio si están; si no, directo por ALSA. */
function salidaDeSonido(): Entorno["sonido"] {
  if (enWindows) return "dsound";
  const base = process.env.XDG_RUNTIME_DIR;
  if (process.env.PULSE_SERVER || (base && fs.existsSync(path.join(base, "pulse", "native")))) return "pa";
  return fs.existsSync("/dev/snd/controlC0") ? "alsa" : null;
}

/** La primera tarjeta de video que la persona puede usar, para la aceleración 3D. */
function tarjetaDeVideo(): string | null {
  for (let i = 128; i < 136; i++) {
    const ruta = `/dev/dri/renderD${i}`;
    try {
      fs.accessSync(ruta, fs.constants.R_OK | fs.constants.W_OK);
      return ruta;
    } catch {
      // Se prueba la siguiente.
    }
  }
  return null;
}

/** Una cápsula en órbita: el proceso de QEMU, sus controles y el globo de memoria. */
export class Mision extends EventEmitter<{ cambio: []; fin: [aviso: string | null] }> {
  estado: EstadoMision = "arrancando";
  readonly lanzamiento = Date.now();
  inicio: number | null = null;
  aviso: string | null = null;
  objetivoMB: number;
  usadaMB: number | null = null;
  presion: Presion = "normal";
  valvulaAutomatica = true;
  /** La ISO que está puesta en el lector ahora. */
  iso: string | null;
  puerta: PuertaPantalla | null = null;

  private qemu: ChildProcess | null = null;
  private tpm: ChildProcess | null = null;
  private qmp: QMP | null = null;
  private socketTPM: string | null = null;
  private registro = -1;
  private reloj: NodeJS.Timeout | null = null;
  private relojApagado: NodeJS.Timeout | null = null;
  private abortada = false;
  private falla = "";
  private guardada = false;
  private terminada = false;
  /** Se cumple cuando el proceso de QEMU termina, con su código y su señal. */
  private salida: Promise<[number | null, NodeJS.Signals | null]> | null = null;
  /** La tarjeta de video para la aceleración 3D, o null sin ella. */
  private tarjeta: string | null = null;
  private sonido: Entorno["sonido"];
  private readonly nombreCorto: string;

  constructor(
    readonly config: ConfigCapsula,
    readonly carpeta: string,
    private readonly acelerador: Entorno["acelerador"],
    private readonly continuar: boolean,
  ) {
    super();
    this.objetivoMB = config.memoriaMB;
    this.iso = config.rutaISO;
    this.nombreCorto = config.id.slice(0, 8).toLowerCase();
    this.sonido = config.audio ? salidaDeSonido() : null;
    if (!enWindows && config.aceleracion3D && acelerador === "kvm") {
      this.tarjeta = tarjetaDeVideo();
      if (!this.tarjeta) {
        this.aviso = t("Tu usuario no puede usar la tarjeta de video de esta computadora (/dev/dri), así que la cápsula despegó sin aceleración 3D.",
          "Your user can't use this computer's graphics card (/dev/dri), so the capsule launched without 3D acceleration.");
      }
    }
  }

  static registro(id: string): string {
    return path.join(registros, `${id}.log`);
  }

  get emulada(): boolean {
    return this.acelerador === "tcg";
  }

  get pid(): number | null {
    return this.qemu?.pid ?? null;
  }

  get minimoMB(): number {
    return Math.min(this.config.memoriaMB, Math.max(1024, Math.round(this.config.memoriaMB / 4 / 256) * 256));
  }

  /** Por qué no se puede suspender, o null si se puede. */
  get sinSuspender(): string | null {
    if (enWindows) {
      return t("QEMU todavía no sabe guardar la memoria de una cápsula cuando la computadora corre Windows.",
        "QEMU can't save a capsule's memory yet when the computer runs Windows.");
    }
    if (this.tarjeta) {
      return t("Con la aceleración 3D encendida, QEMU no puede guardar la memoria de la cápsula.",
        "With 3D acceleration on, QEMU can't save the capsule's memory.");
    }
    return null;
  }

  private cambiar(estado: EstadoMision): void {
    this.estado = estado;
    this.emit("cambio");
  }

  // MARK: Lanzar

  async lanzar(): Promise<void> {
    if (this.terminada) return;
    this.cambiar(this.continuar ? "restaurando" : "arrancando");
    try {
      await this.encender();
    } catch (error) {
      if (this.terminada) return;
      if (!this.qemu || !this.salida) {
        this.aviso = error instanceof Error ? error.message : String(error);
        this.terminar(null, null);
        return;
      }
      // Si QEMU se cerró, su registro dice por qué. Si sigue vivo, lo que falló fue la orden de la app.
      const cerrado = await Promise.race([this.salida.then(() => true), esperar(1500, false)]);
      if (!cerrado) {
        this.falla = error instanceof Error ? error.message : String(error);
        this.qemu.kill("SIGKILL");
      }
      const [codigo, senal] = await this.salida;
      // Sin bocinas ni audífonos, o con una tarjeta de video que no le sirve, QEMU se niega a arrancar: la cápsula
      // despega sin eso. Lo que falla con la tarjeta depende de sus controladores, así que se prueba sin ella.
      if (this.abortada) {
        this.terminar(codigo, senal);
        return;
      }
      if (this.sonido && /sound|audio|pulse|alsa/i.test(ultimoError(Mision.registro(this.config.id)))) {
        this.sonido = null;
        this.aviso = t("Tu computadora no tiene por dónde sonar, así que la cápsula despegó sin sonido.",
          "Your computer has no sound output, so the capsule launched without sound.");
      } else if (this.tarjeta) {
        this.tarjeta = null;
        this.aviso = t("QEMU no pudo usar tu tarjeta de video, así que la cápsula despegó sin aceleración 3D.",
          "QEMU couldn't use your graphics card, so the capsule launched without 3D acceleration.");
      } else {
        this.terminar(codigo, senal);
        return;
      }
      this.qemu = null;
      this.salida = null;
      this.cerrarAyudantes();
      await this.lanzar();
    }
  }

  private async encender(): Promise<void> {
    const rutas = motor();
    const variables = path.join(this.carpeta, "efi-vars.fd");
    if (!fs.existsSync(variables)) {
      fs.copyFileSync(rutas.firmware[this.config.sistema].variables, variables);
      fs.chmodSync(variables, 0o600);
    }
    const suspension = this.continuar ? leerJSON<Suspension>(archivoSuspension(this.carpeta)) : null;
    if (suspension) this.iso = suspension.iso && fs.existsSync(suspension.iso) ? suspension.iso : null;
    // Un disco recién creado solo tiene los índices de qcow2: menos de 1 MB.
    const discoVacio = fs.statSync(path.join(this.carpeta, "disco.qcow2")).size < MIB;
    if (discoVacio && !this.iso) {
      this.aviso = t("Esta cápsula todavía no tiene un sistema. Conéctale una ISO en la lista de prevuelo, o descarga ahí Andromeda Linux.",
        "This capsule doesn't have a system yet. Attach an ISO in the pre-flight checklist, or download Andromeda Linux there.");
    }

    const archivo = Mision.registro(this.config.id);
    if (fs.existsSync(archivo)) fs.renameSync(archivo, archivo.replace(/\.log$/, ".anterior.log"));
    this.registro = fs.openSync(archivo, "w", 0o600);

    if (this.config.sistema === "windows") await this.encenderTPM(rutas.tpm);

    let pantalla = "127.0.0.1:0,to=300,password=on";
    let socketPantalla: string | null = null;
    if (!enWindows) {
      socketPantalla = path.join(carpetaEjecucion(), `${this.nombreCorto}.vnc`);
      fs.rmSync(socketPantalla, { force: true });
      pantalla = `unix:${socketPantalla}`;
    }
    const lista = argumentos(this.config, {
      windows: enWindows,
      acelerador: this.acelerador,
      motor: rutas,
      carpeta: this.carpeta,
      iso: this.iso,
      pantalla,
      sonido: this.sonido,
      socketTPM: this.socketTPM,
      controladores: this.config.rutaControladores,
      tarjeta3D: this.tarjeta,
      continuar: suspension !== null,
    });
    // Alguien pulsó Abortar mientras se preparaba todo.
    if (this.terminada) return;
    fs.writeSync(this.registro, `${rutas.qemu}\n  ${lista.join("\n  ")}\n\n`);

    const qemu = spawn(rutas.qemu, lista, {
      cwd: this.carpeta,
      env: entornoMotor(),
      windowsHide: true,
      stdio: ["pipe", "pipe", this.registro],
    });
    await new Promise<void>((bien, mal) => {
      qemu.once("spawn", bien);
      qemu.once("error", mal);
    });
    this.qemu = qemu;
    this.salida = new Promise((bien) => {
      qemu.once("exit", (codigo, senal) => {
        bien([codigo, senal]);
        // Antes de llegar a órbita, lo que sigue lo decide `lanzar`.
        if (this.inicio !== null) this.terminar(codigo, senal);
      });
    });

    const qmp = new QMP(qemu.stdout!, qemu.stdin!);
    this.qmp = qmp;
    qmp.on("evento", (nombre, datos) => this.evento(nombre, datos));
    await qmp.listo;

    if (enWindows) {
      // La clave va por el control de QEMU y no por sus argumentos, que cualquier programa podría leer.
      const clave = randomBytes(6).toString("base64").slice(0, 8);
      await qmp.pedir("set_password", { protocol: "vnc", password: clave });
      const servidores = await qmp.pedir<{ server: { service: string }[] }[]>("query-vnc-servers");
      this.puerta = { ruta: null, puerto: Number(servidores[0]?.server[0]?.service), clave };
    } else {
      this.puerta = { ruta: socketPantalla, puerto: 0, clave: null };
    }

    if (suspension) await this.cargarMemoria(qmp);
    await qmp.pedir("qom-set", { path: "/machine/peripheral/globo", property: "guest-stats-polling-interval", value: 5 }).catch(() => {});
    this.inicio = Date.now();
    this.cambiar("orbita");
    this.vigilar();
    if (discoVacio && this.iso && this.config.sistema === "windows") void this.pulsarParaInstalar();
  }

  private async encenderTPM(programa: string | null): Promise<void> {
    if (!programa) {
      throw new Falla(t("Las cápsulas de Windows 11 necesitan un TPM 2.0, y solo lo hay cuando la computadora corre Linux.",
        "Windows 11 capsules need a TPM 2.0, which is only available when the computer runs Linux."));
    }
    const estado = path.join(this.carpeta, "tpm");
    fs.mkdirSync(estado, { recursive: true, mode: 0o700 });
    this.socketTPM = path.join(carpetaEjecucion(), `${this.nombreCorto}.tpm`);
    fs.rmSync(this.socketTPM, { force: true });
    // swtpm separa sus opciones con comas: si la ruta trae una, entra por un atajo sin comas.
    let ruta = estado;
    if (ruta.includes(",")) {
      ruta = path.join(carpetaEjecucion(), `${this.nombreCorto}.estado`);
      fs.rmSync(ruta, { force: true });
      fs.symlinkSync(estado, ruta);
    }
    this.tpm = spawn(programa, ["socket", "--tpm2", "--tpmstate", `dir=${ruta}`, "--ctrl", `type=unixio,path=${this.socketTPM}`, "--terminate"],
      { env: entornoMotor(), stdio: ["ignore", this.registro, this.registro] });
    this.tpm.on("error", () => {});
    // swtpm abre su socket enseguida, pero QEMU no espera a que aparezca.
    for (let i = 0; i < 100 && !fs.existsSync(this.socketTPM); i++) await esperar(20);
  }

  /** «Press any key to boot from CD or DVD»: la app aprieta la tecla mientras el disco de la cápsula está vacío. */
  private async pulsarParaInstalar(): Promise<void> {
    for (let i = 0; i < 24 && !this.terminada && this.estado === "orbita"; i++) {
      await esperar(700);
      await this.qmp?.pedir("send-key", { keys: [{ type: "qcode", data: "spc" }] }).catch(() => {});
    }
  }

  // MARK: Lo que cuenta QEMU

  private evento(nombre: string, datos: Record<string, unknown>): void {
    if (nombre === "STOP" && this.estado === "orbita") {
      this.cambiar("pausa");
    } else if (nombre === "RESUME" && this.estado === "pausa") {
      this.cambiar("orbita");
    } else if (nombre === "BLOCK_IO_ERROR") {
      this.aviso = datos.nospace === true
        ? t("El disco donde vive la cápsula se llenó y QEMU la puso en pausa. Libera espacio y pulsa Reanudar.",
          "The disk where the capsule lives is full, so QEMU put it on hold. Free some space and press Resume.")
        : t("La cápsula tuvo un error al leer o escribir su disco.", "The capsule had an error reading or writing its disk.");
      this.emit("cambio");
    }
  }

  /** El TPM, el registro y los sockets de un proceso de QEMU que ya terminó. */
  private cerrarAyudantes(): void {
    if (this.tpm && this.tpm.exitCode === null) this.tpm.kill();
    if (this.registro >= 0) fs.closeSync(this.registro);
    this.registro = -1;
    for (const archivo of [this.puerta?.ruta, this.socketTPM, this.socketTPM?.replace(/\.tpm$/, ".estado")]) {
      if (archivo) fs.rmSync(archivo, { force: true });
    }
  }

  private terminar(codigo: number | null, senal: NodeJS.Signals | null): void {
    if (this.terminada) return;
    this.terminada = true;
    if (this.reloj) clearInterval(this.reloj);
    if (this.relojApagado) clearTimeout(this.relojApagado);
    this.cerrarAyudantes();
    const llego = this.inicio !== null;
    let aviso: string | null = null;
    if (this.guardada || this.abortada) {
      // Terminó como la persona pidió.
    } else if (!this.qemu) {
      aviso = this.aviso;
    } else if (codigo !== 0) {
      const detalle = this.falla || ultimoError(Mision.registro(this.config.id));
      if (this.continuar && !llego) {
        aviso = t("QEMU no pudo cargar la memoria guardada. Si vuelve a pasar, descarta el estado guardado para arrancar desde cero.",
          "QEMU couldn't load the saved memory. If it happens again, discard the saved state to boot fresh.");
      } else if (/Failed to get .*(write|consistent read).* lock|being used by another process/i.test(detalle)) {
        aviso = t("Otra copia de la app ya está usando el disco de esta cápsula.", "Another copy of the app is already using this capsule's disk.");
      } else {
        aviso = (llego
          ? t("QEMU se cerró con un error", "QEMU quit with an error")
          : t("QEMU no pudo arrancar la cápsula", "QEMU couldn't start the capsule"))
          + (detalle ? `: ${detalle}` : senal ? ` (${senal})` : ` (${codigo})`);
      }
    }
    this.qmp = null;
    this.puerta = null;
    this.estado = "tierra";
    this.emit("fin", aviso);
  }

  // MARK: Mandos

  async pausar(): Promise<void> {
    await this.qmp?.pedir("stop");
  }

  async reanudar(): Promise<void> {
    this.aviso = null;
    await this.qmp?.pedir("cont");
  }

  /** Le pide al sistema que se apague solo, como el botón de encendido de una PC. */
  async apagar(): Promise<void> {
    if (this.estado !== "orbita") return;
    await this.qmp?.pedir("system_powerdown");
    this.cambiar("apagando");
    this.relojApagado = setTimeout(() => {
      if (this.estado !== "apagando") return;
      this.aviso = t("El sistema de la cápsula recibió el aviso de apagado y sigue encendido. Quizá pregunta algo en su pantalla.",
        "The capsule's system got the shutdown signal and is still on. It may be asking something on its screen.");
      this.cambiar("orbita");
    }, 60_000);
  }

  /** Corta la corriente: QEMU se cierra al momento, como desenchufar la computadora. */
  abortar(): void {
    this.abortada = true;
    if (this.qemu) this.qemu.kill("SIGKILL");
    else this.terminar(null, null);
  }

  /** Pone otra ISO en el lector, o lo deja vacío. */
  async cambiarISO(ruta: string | null): Promise<void> {
    if (!this.qmp) return;
    if (ruta) {
      await this.qmp.pedir("blockdev-change-medium",
        { id: "lector", filename: ruta, format: "raw", force: true, "read-only-mode": "read-only" });
    } else {
      await this.qmp.pedir("eject", { id: "lector", force: true });
    }
    this.iso = ruta;
    this.emit("cambio");
  }

  // MARK: Suspender

  async suspender(): Promise<void> {
    const qmp = this.qmp;
    if (!qmp || this.sinSuspender || (this.estado !== "orbita" && this.estado !== "pausa")) return;
    const antes = this.estado;
    const archivo = archivoMemoria(this.carpeta);
    descartarMemoria(this.carpeta);
    const libres = fs.statfsSync(this.carpeta);
    if (libres.bavail * libres.bsize < (this.objetivoMB + 512) * MIB) {
      this.aviso = t("No hay espacio para guardar la memoria de la cápsula: apágala o libera espacio en su disco.",
        "There's no room to save the capsule's memory: shut it down or free some space on its disk.");
      this.emit("cambio");
      return;
    }
    this.cambiar("suspendiendo");
    try {
      await qmp.pedir("stop");
      await qmp.pedir("migrate-set-parameters", { "max-bandwidth": 1_099_511_627_776 });
      await qmp.pedir("migrate", { channels: [canal(archivo)] });
      await this.esperarMigracion(qmp);
      const suspension: Suspension = { motor: versionMotor(), iso: this.iso };
      escribirEntero(archivoSuspension(this.carpeta), JSON.stringify(suspension, null, 2));
      this.guardada = true;
      await qmp.pedir("quit").catch(() => {});
    } catch (error) {
      descartarMemoria(this.carpeta);
      if (this.terminada) return;
      this.aviso = t("QEMU no pudo guardar la memoria: ", "QEMU couldn't save the memory: ") + (error as Error).message;
      if (antes === "orbita") await qmp.pedir("cont").catch(() => {});
      this.cambiar(antes);
    }
  }

  private async cargarMemoria(qmp: QMP): Promise<void> {
    await qmp.pedir("migrate-incoming", { channels: [canal(archivoMemoria(this.carpeta))] });
    await this.esperarMigracion(qmp);
    // En cuanto el sistema sigue, su disco cambia y esa memoria ya no corresponde.
    descartarMemoria(this.carpeta);
    await qmp.pedir("cont");
  }

  private async esperarMigracion(qmp: QMP): Promise<void> {
    for (;;) {
      const info = await qmp.pedir<{ status?: string; "error-desc"?: string }>("query-migrate");
      if (info.status === "completed") return;
      if (info.status === "failed" || info.status === "cancelled") throw new Error(info["error-desc"] ?? info.status);
      await esperar(150);
    }
  }

  // MARK: Oxígeno (globo de memoria)

  fijarGlobo(mb: number): void {
    const objetivo = Math.min(this.config.memoriaMB, Math.max(this.minimoMB, Math.round(mb)));
    if (enWindows || objetivo === this.objetivoMB) return;
    this.objetivoMB = objetivo;
    this.qmp?.pedir("balloon", { value: objetivo * MIB }).catch(() => {});
    this.emit("cambio");
  }

  fijarValvula(automatica: boolean): void {
    this.valvulaAutomatica = automatica;
    this.emit("cambio");
    this.aplicarValvula();
  }

  private aplicarValvula(): void {
    if (!this.valvulaAutomatica || this.estado !== "orbita") return;
    const total = this.config.memoriaMB;
    this.fijarGlobo(this.presion === "critica" ? total / 2 : this.presion === "aviso" ? (total * 3) / 4 : total);
  }

  private vigilar(): void {
    this.reloj = setInterval(() => {
      const nueva = medirPresion(this.presion);
      if (nueva !== this.presion) {
        this.presion = nueva;
        this.emit("cambio");
        this.aplicarValvula();
      }
      void this.leerMemoriaUsada();
    }, 3000);
  }

  private async leerMemoriaUsada(): Promise<void> {
    if (this.estado !== "orbita" || !this.qmp) return;
    try {
      const datos = await this.qmp.pedir<{ stats: Record<string, number>; "last-update": number }>("qom-get",
        { path: "/machine/peripheral/globo", property: "guest-stats" });
      const { actual } = await this.qmp.pedir<{ actual: number }>("query-balloon");
      const total = datos.stats["stat-total-memory"] ?? -1;
      const libre = datos.stats["stat-available-memory"] ?? -1;
      // El sistema de la cápsula cuenta como ocupada la memoria que el globo ya devolvió a la computadora.
      const enGlobo = Math.max(0, this.config.memoriaMB * MIB - actual);
      // Sin dato, QEMU contesta el número más grande que cabe en 64 bits.
      const usada = datos["last-update"] > 0 && total > 0 && libre >= 0 && total < 2 ** 50 && libre <= total
        ? Math.round(Math.max(0, total - libre - enGlobo) / MIB)
        : null;
      if (usada !== this.usadaMB && (usada === null || this.usadaMB === null || Math.abs(usada - this.usadaMB) >= 16)) {
        this.usadaMB = usada;
        this.emit("cambio");
      }
    } catch {
      // Sin controlador de globo no hay dato.
    }
  }
}

const canal = (archivo: string) => ({ "channel-type": "main", addr: { transport: "file", filename: archivo, offset: 0 } });

/** Qué tan apretada está la memoria de la computadora. Para bajar de nivel pide algo más de aire, y así no titubea. */
export function medirPresion(antes: Presion, libre = os.freemem(), total = os.totalmem()): Presion {
  const aviso = Math.max(total * 0.1, 1024 * MIB);
  const critica = Math.max(total * 0.05, 512 * MIB);
  if (libre < critica || (antes === "critica" && libre < critica * 1.4)) return "critica";
  if (libre < aviso || (antes !== "normal" && libre < aviso * 1.3)) return "aviso";
  return "normal";
}

/** La última línea útil del registro de QEMU, sin la hora ni la ruta del programa. */
function ultimoError(archivo: string): string {
  let texto = "";
  try {
    texto = fs.readFileSync(archivo, "utf8");
  } catch {
    return "";
  }
  const lineas = texto.split("\n").map((x) => x.trim())
    .filter((x) => /qemu-system/.test(x) && !/warning:/.test(x) && !x.endsWith("qemu-system-x86_64") && !x.endsWith(".exe"));
  const ultima = lineas.pop() ?? "";
  return ultima.replace(/^\S*Z\s+/, "").replace(/^.*?qemu-system-x86_64(\.exe)?:\s*/, "").slice(0, 300);
}

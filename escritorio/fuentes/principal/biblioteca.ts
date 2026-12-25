import { clipboard, shell } from "electron";
import { randomBytes, randomUUID } from "node:crypto";
import { EventEmitter } from "node:events";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import * as formato from "../comun/formato.ts";
import type { Aceleracion, Capsula, ConfigCapsula, Equipo, Instantanea, Sistema } from "../comun/tipos.ts";
import * as discos from "./discos.ts";
import { Esclusa } from "./esclusa.ts";
import { Falla, t } from "./idioma.ts";
import { descartarMemoria, estaSuspendida, Mision } from "./mision.ts";
import { qemuImg } from "./motor.ts";
import { capsulas as raiz, enWindows, escribirEntero, leerJSON } from "./rutas.ts";
import { type RaizCompartida, RUTA_PORTAPAPELES, ServidorCarpetas } from "./servidor.ts";

export const DISCO_MINIMO = 8;
export const DISCO_MAXIMO = 4096;
const WINDOWS = { memoriaMB: 4096, discoGB: 64 };
const GIB = 1024 ** 3;

/** Lo que interesa de «qemu-img info». */
interface InfoDisco {
  format: string;
  "virtual-size": number;
  "backing-filename"?: string;
  "format-specific"?: { data?: { "data-file"?: string } };
}

/** Lo que la app sabe de una cápsula mientras está abierta. */
interface Registro {
  config: ConfigCapsula;
  carpeta: string;
  externa: boolean;
  desconectada: boolean;
  aviso: string | null;
  mision: Mision | null;
  esclusa: Esclusa;
  servidor: ServidorCarpetas;
  instantaneas: Instantanea[];
  usoDisco: number;
}

/** El hangar: todas las cápsulas (en esta computadora o en otros discos), sus misiones y sus instantáneas. */
export class Biblioteca extends EventEmitter<{ cambio: []; sonido: [string]; mostrar: [id: string] }> {
  private registros = new Map<string, Registro>();
  trabajando: string | null = null;
  equipo: Equipo;
  aceleracion: Aceleracion = { tipo: "revisando" };

  constructor() {
    super();
    const hilos = os.availableParallelism();
    const memoriaMB = Math.floor(os.totalmem() / 1024 ** 2);
    this.equipo = {
      hilos,
      nucleos: discos.nucleosFisicos(),
      memoriaMB,
      cpuMaximo: Math.min(hilos, 64),
      // Deja al menos 2 GB para la computadora.
      memoriaMaximaMB: Math.max(3072, memoriaMB - 2048),
      nombre: os.cpus()[0]?.model.trim() ?? "",
    };
    this.cargar();
    // Los discos externos que se conectan o se quitan se notan solos.
    setInterval(() => this.buscarDiscos(), 4000).unref();
  }

  // MARK: Leer

  private cargar(): void {
    const lista: [ConfigCapsula, string, boolean, boolean][] = [];
    for (const archivo of fs.readdirSync(raiz)) {
      const ruta = path.join(raiz, archivo);
      if (archivo.endsWith(".capsula")) {
        const config = leerConfig(ruta);
        if (config && archivo === `${config.id}.capsula`) lista.push([config, ruta, false, false]);
      } else if (archivo.endsWith(".enlace")) {
        const enlace = discos.leerEnlace(ruta);
        if (!enlace || archivo !== `${enlace.config.id}.enlace`) continue;
        const config = leerConfig(enlace.ruta);
        const esta = config?.id === enlace.config.id;
        lista.push([esta ? config! : completar(enlace.config), enlace.ruta, true, !esta]);
      }
    }
    lista.sort((a, b) => a[0].creada.localeCompare(b[0].creada));
    for (const [config, carpeta, externa, desconectada] of lista) this.registrar(config, carpeta, externa, desconectada);
  }

  private registrar(config: ConfigCapsula, carpeta: string, externa: boolean, desconectada = false): Registro {
    const esclusa = new Esclusa(path.join(carpeta, "esclusa"));
    const registro: Registro = {
      config, carpeta, externa, desconectada, aviso: null, mision: null, esclusa, instantaneas: [], usoDisco: 0,
      servidor: new ServidorCarpetas({
        capsula: () => registro.config.nombre,
        raices: () => this.raices(registro),
        pid: () => registro.mision?.pid ?? null,
        alCambiar: () => esclusa.leer(),
        alCopiar: (texto) => {
          if (registro.config.portapapeles) void copiarDeLaCapsula(texto);
        },
      }),
    };
    esclusa.on("cambio", () => this.emit("cambio"));
    this.registros.set(config.id, registro);
    if (!desconectada) this.refrescar(registro);
    return registro;
  }

  private refrescar(r: Registro): void {
    r.instantaneas = leerInstantaneas(r.carpeta);
    try {
      const datos = fs.statSync(path.join(r.carpeta, "disco.qcow2"));
      r.usoDisco = enWindows ? datos.size : datos.blocks * 512;
    } catch {
      r.usoDisco = 0;
    }
    if (r.config.esclusa) r.esclusa.vigilar();
    else r.esclusa.dejarDeVigilar();
  }

  /** Mira si apareció o se fue el disco de alguna cápsula que vive fuera. */
  buscarDiscos(): void {
    let cambio = false;
    for (const r of this.registros.values()) {
      if (!r.externa) continue;
      const config = leerConfig(r.carpeta);
      const falta = config?.id !== r.config.id;
      if (falta === r.desconectada) continue;
      cambio = true;
      r.desconectada = falta;
      if (falta) {
        r.esclusa.dejarDeVigilar();
        if (r.mision) {
          r.mision.abortar();
          r.aviso = t(`Se desconectó «${discos.nombreDelLugar(r.carpeta)}» y la cápsula se detuvo.`,
            `“${discos.nombreDelLugar(r.carpeta)}” was disconnected and the capsule stopped.`);
        }
      } else {
        r.config = config!;
        this.refrescar(r);
      }
    }
    if (cambio) this.emit("cambio");
  }

  private raices(r: Registro): RaizCompartida[] {
    const lista: RaizCompartida[] = [];
    if (r.config.esclusa) lista.push({ nombre: "Esclusa", carpeta: r.esclusa.carpeta, soloLectura: false });
    const compartida = r.config.rutaCompartida;
    if (compartida && fs.existsSync(compartida)) {
      let nombre = path.basename(compartida) || t("Compartida", "Shared");
      if (nombre.toLowerCase() === "esclusa") nombre += " 2";
      lista.push({ nombre, carpeta: compartida, soloLectura: r.config.compartidaSoloLectura });
    }
    return lista;
  }

  /** Lo que ve la interfaz. */
  vista(): Capsula[] {
    return [...this.registros.values()].map((r) => {
      const m = r.mision;
      return {
        config: r.config,
        estado: m?.estado ?? "tierra",
        inicio: m?.inicio ?? null,
        lanzamiento: m?.lanzamiento ?? null,
        aviso: m?.aviso ?? r.aviso,
        suspendida: m === null && !r.desconectada && estaSuspendida(r.carpeta),
        desconectada: r.desconectada,
        externa: r.externa,
        lugar: r.externa ? discos.nombreDelLugar(r.carpeta) : t("esta computadora", "this computer"),
        ruta: r.carpeta,
        usoDisco: r.usoDisco,
        objetivoMB: m?.objetivoMB ?? r.config.memoriaMB,
        minimoMB: m?.minimoMB ?? 1024,
        usadaMB: m?.usadaMB ?? null,
        valvulaAutomatica: m?.valvulaAutomatica ?? true,
        presion: m?.presion ?? "normal",
        instantaneas: r.instantaneas,
        esclusa: r.esclusa.estado,
        direccionCarpetas: m && this.raices(r).length > 0 ? r.servidor.direccion : null,
        direccionPortapapeles: m && r.config.portapapeles && r.servidor.direccion ? r.servidor.direccion + RUTA_PORTAPAPELES : null,
        sinSuspender: m?.sinSuspender ?? null,
        emulada: m?.emulada ?? false,
        isoPuesta: m ? m.iso : null,
      };
    });
  }

  // MARK: Ayudantes

  registro(id: string): Registro {
    const r = this.registros.get(id);
    if (!r) throw new Falla(t("Esa cápsula ya no está.", "That capsule is gone."));
    return r;
  }

  mision(id: string): Mision {
    const { mision } = this.registro(id);
    if (!mision) throw new Falla(t("La cápsula está en tierra.", "The capsule is on the pad."));
    return mision;
  }

  get enOrbita(): Mision[] {
    return [...this.registros.values()].flatMap((r) => (r.mision ? [r.mision] : []));
  }

  isosEnUso(): string[] {
    return [...this.registros.values()].flatMap((r) => (r.config.rutaISO ? [r.config.rutaISO] : []));
  }

  private enTierra(id: string): Registro {
    const r = this.registro(id);
    if (r.desconectada) {
      throw new Falla(t(`Conecta el disco «${discos.nombreDelLugar(r.carpeta)}» para usar esta cápsula.`,
        `Connect the “${discos.nombreDelLugar(r.carpeta)}” disk to use this capsule.`));
    }
    if (r.mision) throw new Falla(t("Apaga la cápsula primero.", "Shut the capsule down first."));
    return r;
  }

  /** Hace un trabajo largo con archivos y lo anuncia. Solo uno a la vez. */
  private async trabajar<T>(mensaje: string, trabajo: () => Promise<T>): Promise<T> {
    if (this.trabajando) throw new Falla(t("Espera a que termine lo que está en curso.", "Wait for the current task to finish."));
    this.trabajando = mensaje;
    this.emit("cambio");
    try {
      return await trabajo();
    } finally {
      this.trabajando = null;
      this.emit("cambio");
    }
  }

  private guardar(r: Registro): void {
    escribirEntero(path.join(r.carpeta, "config.json"), JSON.stringify(r.config, null, 2));
    if (r.externa) discos.escribirEnlace({ ruta: r.carpeta, config: r.config });
  }

  // MARK: Crear, cambiar y borrar

  borrador(sistema: Sistema): ConfigCapsula {
    const { nucleos, memoriaMB } = this.equipo;
    const windows = sistema === "windows";
    const cuarto = Math.floor(memoriaMB / 4 / 1024) * 1024;
    return {
      id: randomUUID().toUpperCase(),
      nombre: "",
      sistema,
      cpus: Math.max(1, Math.min(this.equipo.cpuMaximo, windows ? Math.max(2, Math.min(4, nucleos)) : Math.max(2, Math.min(4, Math.floor(nucleos / 2))))),
      memoriaMB: windows ? Math.max(WINDOWS.memoriaMB, Math.min(8192, cuarto * 2)) : Math.max(2048, Math.min(8192, cuarto)),
      discoGB: windows ? 128 : 64,
      rutaISO: null,
      isoPrimero: false,
      rutaControladores: null,
      rutaCompartida: null,
      compartidaSoloLectura: false,
      anchoPantalla: 1920,
      altoPantalla: 1080,
      pantallaAdaptable: true,
      audio: true,
      microfono: false,
      portapapeles: true,
      esclusa: true,
      atajosDelSistema: true,
      aceleracion3D: false,
      direccionMAC: nuevaMAC(),
      creada: new Date().toISOString(),
    };
  }

  private revisar(config: ConfigCapsula, nueva: boolean): ConfigCapsula {
    const c = completar(config);
    c.nombre = c.nombre.trim().slice(0, 80);
    if (!c.nombre) throw new Falla(t("Ponle un nombre a la cápsula.", "Give the capsule a name."));
    c.cpus = Math.max(1, Math.min(this.equipo.cpuMaximo, Math.round(c.cpus)));
    c.memoriaMB = Math.max(1024, Math.min(this.equipo.memoriaMaximaMB, Math.round(c.memoriaMB)));
    const minimo = c.sistema === "windows" ? WINDOWS.discoGB : DISCO_MINIMO;
    if (nueva && (!Number.isInteger(c.discoGB) || c.discoGB < minimo || c.discoGB > DISCO_MAXIMO)) {
      throw new Falla(t(`El disco va de ${minimo} a ${DISCO_MAXIMO} GB.`, `The disk goes from ${minimo} to ${DISCO_MAXIMO} GB.`));
    }
    return c;
  }

  async crear(borrador: ConfigCapsula, destino: string | null): Promise<string> {
    const config = this.revisar(borrador, true);
    config.id = randomUUID().toUpperCase();
    config.creada = new Date().toISOString();
    if (destino) {
      const { error } = await discos.revisarDestino(destino, config.discoGB);
      if (error) throw new Falla(error);
    }
    const carpeta = destino ? discos.paqueteLibre(config.nombre, destino) : path.join(raiz, `${config.id}.capsula`);
    return this.trabajar(t("Preparando la cápsula…", "Preparing the capsule…"), async () => {
      try {
        fs.mkdirSync(carpeta, { recursive: true });
        await qemuImg("create", "-q", "-f", "qcow2", path.join(carpeta, "disco.qcow2"), `${config.discoGB}G`);
        const r = this.registrar(config, carpeta, destino !== null);
        this.guardar(r);
        return config.id;
      } catch (error) {
        this.registros.delete(config.id);
        fs.rmSync(carpeta, { recursive: true, force: true });
        fs.rmSync(discos.rutaEnlace(config.id), { force: true });
        throw new Falla(t("No pude crear la cápsula: ", "Couldn't create the capsule: ") + (error as Error).message);
      }
    });
  }

  /** Cambia los ajustes de una cápsula en tierra. */
  actualizar(config: ConfigCapsula): boolean {
    const r = this.registro(config.id);
    if (r.mision) {
      // En órbita solo cambia lo que no toca a la computadora virtual.
      const enVivo: (keyof ConfigCapsula)[] = ["nombre", "pantallaAdaptable", "atajosDelSistema", "rutaCompartida", "compartidaSoloLectura"];
      const nueva = { ...r.config };
      for (const clave of enVivo) Object.assign(nueva, { [clave]: config[clave] });
      r.config = this.revisar(nueva, false);
    } else {
      this.enTierra(config.id);
      const nueva = this.revisar({ ...config, discoGB: r.config.discoGB, sistema: r.config.sistema, creada: r.config.creada }, false);
      // Con otro equipo virtual, la memoria suspendida ya no se puede cargar.
      if (!mismoEquipo(r.config, nueva)) descartarMemoria(r.carpeta);
      r.config = nueva;
    }
    this.guardar(r);
    this.refrescar(r);
    this.emit("cambio");
    return true;
  }

  /** Conecta la ISO que se acaba de descargar a la cápsula que la pidió, si sigue en tierra y sin ISO. */
  conectarISO(id: string, iso: string): void {
    const r = this.registros.get(id);
    if (!r || r.mision || r.desconectada || r.config.rutaISO || r.config.sistema !== "linux" || estaSuspendida(r.carpeta)) return;
    this.actualizar({ ...r.config, rutaISO: iso });
  }

  /** Manda la cápsula a la Papelera. Si su disco no está conectado, solo la quita de la lista. */
  async eliminar(id: string): Promise<void> {
    const r = this.registro(id);
    if (!r.desconectada) {
      this.enTierra(id);
      r.esclusa.dejarDeVigilar();
      try {
        await shell.trashItem(r.carpeta);
      } catch (error) {
        this.refrescar(r);
        throw new Falla(t("No pude mandarla a la Papelera: ", "Couldn't move it to the Trash: ") + (error as Error).message);
      }
    }
    if (r.externa) fs.rmSync(discos.rutaEnlace(id), { force: true });
    fs.rmSync(Mision.registro(id), { force: true });
    this.registros.delete(id);
    this.emit("cambio");
  }

  /** Otra cápsula igual junto a la original, con su propia identidad. Las instantáneas no se copian. */
  async duplicar(id: string): Promise<string> {
    const r = this.enTierra(id);
    if (estaSuspendida(r.carpeta)) {
      throw new Falla(t("Continúa la misión suspendida y apágala, o descarta su estado, antes de duplicarla.",
        "Continue the suspended mission and shut it down, or discard its state, before duplicating it."));
    }
    const config = nuevaIdentidad(r.config);
    const carpeta = r.externa ? discos.paqueteLibre(config.nombre, path.dirname(r.carpeta)) : path.join(raiz, `${config.id}.capsula`);
    this.revisarEspacio(r, path.dirname(carpeta));
    return this.trabajar(t("Duplicando cápsula…", "Duplicating capsule…"), async () => {
      try {
        fs.mkdirSync(carpeta);
        const disco = path.join(carpeta, "disco.qcow2");
        await copiar(path.join(r.carpeta, "disco.qcow2"), disco);
        // Las instantáneas viven dentro del disco: la copia empieza sin ellas.
        for (const foto of r.instantaneas) await qemuImg("snapshot", "-d", foto.id, disco);
        for (const nombre of ["efi-vars.fd", "tpm"]) {
          const origen = path.join(r.carpeta, nombre);
          if (fs.existsSync(origen)) await copiar(origen, path.join(carpeta, nombre));
        }
        const nuevo = this.registrar(config, carpeta, r.externa);
        this.guardar(nuevo);
        return config.id;
      } catch (error) {
        this.registros.delete(config.id);
        fs.rmSync(carpeta, { recursive: true, force: true });
        throw new Falla(t("No pude duplicar la cápsula: ", "Couldn't duplicate the capsule: ") + (error as Error).message);
      }
    });
  }

  private revisarEspacio(r: Registro, carpeta: string): void {
    // En Btrfs o XFS la copia es un clon y no ocupa espacio; ahí no hay nada que revisar.
    const libres = discos.espacioLibre(carpeta);
    const necesita = r.usoDisco + 512 * 1024 ** 2;
    if (libres !== null && libres < necesita && !clona(carpeta)) {
      throw new Falla(t(`No cabe la copia: hacen falta ${formato.bytes(necesita)} y quedan ${formato.bytes(libres)}.`,
        `The copy doesn't fit: it needs ${formato.bytes(necesita)} and ${formato.bytes(libres)} are left.`));
    }
  }

  async exportar(id: string, carpeta: string): Promise<void> {
    const r = this.enTierra(id);
    this.revisarEspacio(r, carpeta);
    const destino = discos.paqueteLibre(r.config.nombre, carpeta);
    await this.trabajar(t("Exportando cápsula…", "Exporting capsule…"), async () => {
      try {
        fs.mkdirSync(destino);
        for (const nombre of ["config.json", "disco.qcow2", "efi-vars.fd", "tpm", "instantaneas"]) {
          const origen = path.join(r.carpeta, nombre);
          if (fs.existsSync(origen)) await copiar(origen, path.join(destino, nombre));
        }
      } catch (error) {
        fs.rmSync(destino, { recursive: true, force: true });
        throw new Falla(t("No pude exportar la cápsula: ", "Couldn't export the capsule: ") + (error as Error).message);
      }
    });
    shell.showItemInFolder(destino);
  }

  /** Lo que hay en una carpeta que la persona eligió para importar. */
  async reconocer(carpeta: string): Promise<{ config: ConfigCapsula; deMac: boolean; yaEsta: string | null }> {
    const config = leerConfig(carpeta);
    if (!config) throw new Falla(t("Esa carpeta no es una cápsula: le falta config.json.", "That folder isn't a capsule: config.json is missing."));
    const qcow2 = fs.existsSync(path.join(carpeta, "disco.qcow2"));
    const crudo = fs.existsSync(path.join(carpeta, "disco.img"));
    if (!qcow2 && !crudo) throw new Falla(t("A esa cápsula le falta su disco.", "That capsule is missing its disk."));
    if (qcow2) {
      // Un disco qcow2 puede apoyarse en otro archivo: una cápsula ajena podría así asomarse a los de esta computadora.
      const info = JSON.parse(await qemuImg("info", "--output=json", path.join(carpeta, "disco.qcow2"))) as InfoDisco;
      if (info.format !== "qcow2" || info["backing-filename"] || info["format-specific"]?.data?.["data-file"]) {
        throw new Falla(t("El disco de esa cápsula depende de otro archivo, así que no la agregué.", "That capsule's disk depends on another file, so I didn't add it."));
      }
    }
    const yaEsta = [...this.registros.values()].find((r) => path.resolve(r.carpeta) === path.resolve(carpeta) && !r.desconectada);
    return { config, deMac: !qcow2, yaEsta: yaEsta?.config.id ?? null };
  }

  /** Usa la cápsula desde donde está: la app solo guarda un enlace a ella. */
  enlazar(carpeta: string, original: ConfigCapsula): string {
    let config = original;
    const existente = this.registros.get(config.id);
    if (existente && !existente.desconectada) config = nuevaIdentidad(config);
    try {
      fs.accessSync(carpeta, fs.constants.W_OK);
    } catch {
      throw new Falla(t("Esa cápsula está en un disco de solo lectura. Cópiala a esta computadora.", "That capsule is on a read-only disk. Copy it to this computer."));
    }
    const r = this.registrar(config, carpeta, true);
    this.guardar(r);
    this.emit("cambio");
    return config.id;
  }

  /** Copia la cápsula a la carpeta de la app. El disco de una cápsula de Mac se convierte. */
  async copiarAdentro(origen: string, original: ConfigCapsula, deMac: boolean): Promise<string> {
    const config = this.registros.has(original.id) ? nuevaIdentidad(original) : { ...original };
    const carpeta = path.join(raiz, `${config.id}.capsula`);
    const mensaje = deMac
      ? t("Convirtiendo la cápsula de Mac…", "Converting the Mac capsule…")
      : t("Importando cápsula…", "Importing capsule…");
    return this.trabajar(mensaje, async () => {
      try {
        fs.mkdirSync(carpeta);
        const disco = path.join(carpeta, "disco.qcow2");
        if (deMac) await qemuImg("convert", "-f", "raw", "-O", "qcow2", "-W", path.join(origen, "disco.img"), disco);
        else await copiar(path.join(origen, "disco.qcow2"), disco);
        // La NVRAM de una cápsula Linux de Mac es de otro formato: aquí arranca por la ruta estándar del disco.
        for (const nombre of ["efi-vars.fd", "tpm", ...(deMac ? [] : ["instantaneas"])]) {
          if (fs.existsSync(path.join(origen, nombre))) await copiar(path.join(origen, nombre), path.join(carpeta, nombre));
        }
        config.discoGB = Math.max(1, Math.round((JSON.parse(await qemuImg("info", "--output=json", disco)) as InfoDisco)["virtual-size"] / GIB));
        const r = this.registrar(config, carpeta, false);
        this.guardar(r);
        return config.id;
      } catch (error) {
        this.registros.delete(config.id);
        fs.rmSync(carpeta, { recursive: true, force: true });
        throw new Falla(t("No pude importar la cápsula: ", "Couldn't import the capsule: ") + (error as Error).message);
      }
    });
  }

  // MARK: Instantáneas

  async tomarInstantanea(id: string, nombre: string): Promise<void> {
    const r = this.enTierra(id);
    if (estaSuspendida(r.carpeta)) {
      throw new Falla(t("Descarta o continúa la misión suspendida antes de tomar una instantánea.", "Discard or continue the suspended mission before taking a snapshot."));
    }
    const foto: Instantanea = { id: randomUUID().toUpperCase(), nombre: nombre.slice(0, 120), fecha: new Date().toISOString() };
    const carpeta = path.join(r.carpeta, "instantaneas", foto.id);
    await this.trabajar(t("Tomando instantánea…", "Taking snapshot…"), async () => {
      try {
        fs.mkdirSync(carpeta, { recursive: true });
        await copiarFirmware(r.carpeta, carpeta);
        await qemuImg("snapshot", "-c", foto.id, path.join(r.carpeta, "disco.qcow2"));
        escribirEntero(path.join(carpeta, "info.json"), JSON.stringify(foto, null, 2));
      } catch (error) {
        fs.rmSync(carpeta, { recursive: true, force: true });
        throw error;
      }
    });
    this.refrescar(r);
    this.emit("cambio");
  }

  async restaurarInstantanea(id: string, foto: string): Promise<void> {
    const r = this.enTierra(id);
    const carpeta = this.carpetaInstantanea(r, foto);
    await this.trabajar(t("Volviendo a la instantánea…", "Restoring snapshot…"), async () => {
      await qemuImg("snapshot", "-a", foto, path.join(r.carpeta, "disco.qcow2"));
      await copiarFirmware(carpeta, r.carpeta);
      // La memoria suspendida corresponde al disco de antes.
      descartarMemoria(r.carpeta);
    });
    this.refrescar(r);
    this.emit("cambio");
  }

  async borrarInstantanea(id: string, foto: string): Promise<void> {
    const r = this.enTierra(id);
    const carpeta = this.carpetaInstantanea(r, foto);
    await this.trabajar(t("Borrando instantánea…", "Deleting snapshot…"), async () => {
      await qemuImg("snapshot", "-d", foto, path.join(r.carpeta, "disco.qcow2")).catch((error: Error) => {
        if (!/not found/i.test(error.message)) throw error;
      });
      fs.rmSync(carpeta, { recursive: true, force: true });
    });
    this.refrescar(r);
    this.emit("cambio");
  }

  private carpetaInstantanea(r: Registro, foto: string): string {
    if (!r.instantaneas.some((x) => x.id === foto)) throw new Falla(t("Esa instantánea ya no está.", "That snapshot is gone."));
    return path.join(r.carpeta, "instantaneas", foto);
  }

  // MARK: Misiones

  async lanzar(id: string): Promise<void> {
    const r = this.enTierra(id);
    if (this.trabajando) throw new Falla(t("Espera a que termine lo que está en curso.", "Wait for the current task to finish."));
    // Una cápsula hecha en otra computadora puede pedir más de lo que tiene esta.
    const c = {
      ...r.config,
      cpus: Math.min(r.config.cpus, this.equipo.cpuMaximo),
      memoriaMB: Math.min(r.config.memoriaMB, this.equipo.memoriaMaximaMB),
    };
    const continuar = estaSuspendida(r.carpeta);
    if (!continuar && c.rutaISO && !fs.existsSync(c.rutaISO)) {
      throw new Falla(t(`No encuentro la ISO: ${c.rutaISO}. Quítala o elige otra.`, `Can't find the ISO: ${c.rutaISO}. Remove it or choose another one.`));
    }
    const libre = os.freemem() / 1024 ** 2;
    if (libre < Math.min(c.memoriaMB * 0.4, 1500)) {
      throw new Falla(t(`A tu computadora le quedan ${formato.memoria(Math.max(1, Math.round(libre / 102.4)) * 102.4)} de RAM libres: cierra algo antes de lanzar la cápsula.`,
        `Your computer has ${formato.memoria(Math.max(1, Math.round(libre / 102.4)) * 102.4)} of free RAM: close something before launching the capsule.`));
    }
    r.aviso = null;
    const acelerador = this.aceleracion.tipo === "lista" ? (enWindows ? "whpx" : "kvm") : "tcg";
    const mision = new Mision(c, r.carpeta, acelerador, continuar);
    r.mision = mision;
    mision.on("cambio", () => this.emit("cambio"));
    mision.on("fin", (aviso) => {
      r.mision = null;
      // Si la cápsula se detuvo porque se fue su disco, ese aviso ya está puesto.
      r.aviso = aviso ?? r.aviso;
      r.servidor.cerrar();
      this.refrescar(r);
      this.emit("sonido", "quindar-fin");
      this.emit("cambio");
    });
    this.emit("sonido", "quindar-inicio");
    if (c.esclusa || c.rutaCompartida || c.portapapeles) {
      if (c.esclusa) r.esclusa.crear();
      await r.servidor.abrir(puertoPreferido(c.id));
    }
    await mision.lanzar();
  }

  descartarEstado(id: string): void {
    descartarMemoria(this.enTierra(id).carpeta);
    this.emit("cambio");
  }

  async cambiarISO(id: string, ruta: string | null): Promise<void> {
    const r = this.registro(id);
    if (!r.mision) return;
    await r.mision.cambiarISO(ruta);
    r.config = { ...r.config, rutaISO: ruta };
    this.guardar(r);
    this.emit("cambio");
  }

  olvidarAviso(id: string): void {
    const r = this.registro(id);
    r.aviso = null;
    if (r.mision) r.mision.aviso = null;
    this.emit("cambio");
  }
}

// MARK: - Ayudantes

async function copiarDeLaCapsula(texto: string): Promise<void> {
  const mio = enWindows ? texto.replace(/\r?\n/g, "\r\n") : texto;
  if ((await clipboard.readText()) !== mio) await clipboard.writeText(mio);
}

function leerConfig(carpeta: string): ConfigCapsula | null {
  const datos = leerJSON<Partial<ConfigCapsula>>(path.join(carpeta, "config.json"));
  if (!datos || typeof datos.id !== "string" || !/^[0-9a-f-]{36}$/i.test(datos.id) || typeof datos.nombre !== "string") return null;
  return completar(datos);
}

/** Llena lo que falte (cápsulas de Mac o de versiones anteriores) y descarta lo que no se conozca. */
function completar(d: Partial<ConfigCapsula>): ConfigCapsula {
  const numero = (x: unknown, siNo: number) => (typeof x === "number" && Number.isFinite(x) && x > 0 ? x : siNo);
  const texto = (x: unknown) => (typeof x === "string" && x ? x : null);
  return {
    id: String(d.id).toUpperCase(),
    nombre: String(d.nombre ?? ""),
    sistema: d.sistema === "windows" ? "windows" : "linux",
    cpus: numero(d.cpus, 2),
    memoriaMB: numero(d.memoriaMB, 4096),
    discoGB: numero(d.discoGB, 64),
    rutaISO: texto(d.rutaISO),
    isoPrimero: d.isoPrimero === true,
    rutaControladores: texto(d.rutaControladores),
    rutaCompartida: texto(d.rutaCompartida),
    compartidaSoloLectura: d.compartidaSoloLectura === true,
    anchoPantalla: numero(d.anchoPantalla, 1920),
    altoPantalla: numero(d.altoPantalla, 1080),
    pantallaAdaptable: d.pantallaAdaptable !== false,
    audio: d.audio !== false,
    microfono: d.microfono === true,
    portapapeles: d.portapapeles !== false,
    esclusa: d.esclusa !== false,
    atajosDelSistema: d.atajosDelSistema !== false,
    aceleracion3D: d.aceleracion3D === true,
    direccionMAC: /^([0-9a-f]{2}:){5}[0-9a-f]{2}$/i.test(d.direccionMAC ?? "") ? d.direccionMAC! : nuevaMAC(),
    creada: texto(d.creada) ?? new Date().toISOString(),
  };
}

/** Si dos configuraciones arman la misma computadora virtual. */
function mismoEquipo(a: ConfigCapsula, b: ConfigCapsula): boolean {
  const claves: (keyof ConfigCapsula)[] = ["cpus", "memoriaMB", "rutaISO", "isoPrimero", "rutaControladores", "anchoPantalla", "altoPantalla",
    "audio", "microfono", "portapapeles", "aceleracion3D", "direccionMAC"];
  return claves.every((clave) => a[clave] === b[clave]);
}

/** Una dirección de red local, con el prefijo que usa QEMU. */
function nuevaMAC(): string {
  return ["52", "54", "00", ...randomBytes(3).toString("hex").match(/../g)!].join(":");
}

function nuevaIdentidad(config: ConfigCapsula): ConfigCapsula {
  return {
    ...config,
    id: randomUUID().toUpperCase(),
    direccionMAC: nuevaMAC(),
    nombre: config.nombre + t(" (copia)", " (copy)"),
    creada: new Date().toISOString(),
  };
}

function leerInstantaneas(carpeta: string): Instantanea[] {
  const base = path.join(carpeta, "instantaneas");
  let nombres: string[] = [];
  try {
    nombres = fs.readdirSync(base);
  } catch {
    return [];
  }
  return nombres.flatMap((x) => leerJSON<Instantanea>(path.join(base, x, "info.json")) ?? [])
    .sort((a, b) => b.fecha.localeCompare(a.fecha));
}

/** Copia un archivo o una carpeta; donde el disco lo permite (Btrfs, XFS, ReFS) es un clon al instante. */
async function copiar(origen: string, destino: string): Promise<void> {
  fs.rmSync(destino, { recursive: true, force: true });
  await fs.promises.cp(origen, destino, { recursive: true, mode: fs.constants.COPYFILE_FICLONE, preserveTimestamps: true });
}

/** Las variables UEFI y el TPM van con el disco: sin ellos, Windows podría no reconocer la máquina al volver. */
async function copiarFirmware(origen: string, destino: string): Promise<void> {
  for (const nombre of ["efi-vars.fd", "tpm"]) {
    if (fs.existsSync(path.join(origen, nombre))) await copiar(path.join(origen, nombre), path.join(destino, nombre));
  }
}

function clona(carpeta: string): boolean {
  const a = path.join(carpeta, `.clon-${process.pid}`);
  try {
    fs.writeFileSync(a, "x");
    fs.copyFileSync(a, `${a}-2`, fs.constants.COPYFILE_FICLONE_FORCE);
    return true;
  } catch {
    return false;
  } finally {
    fs.rmSync(a, { force: true });
    fs.rmSync(`${a}-2`, { force: true });
  }
}

/** Cada cápsula abre sus carpetas siempre en el mismo puerto, si está libre: así sirven los marcadores del navegador. */
function puertoPreferido(id: string): number {
  let suma = 0x811c9dc5;
  for (const letra of id) suma = Math.imul(suma ^ letra.charCodeAt(0), 0x01000193) >>> 0;
  return 18000 + (suma % 8000);
}

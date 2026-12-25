import { EventEmitter } from "node:events";
import fs from "node:fs";
import path from "node:path";
import { shell } from "electron";
import type { Carga, EstadoEsclusa } from "../comun/tipos.ts";
import { t } from "./idioma.ts";

/** Los nombres que empiezan así son copias a medias. */
export const A_MEDIAS = ".capsula-a-medias-";

/** Un nombre libre en la carpeta: «foto.png», «foto 2.png»… */
export function nombreLibre(carpeta: string, nombre: string): string {
  const { name, ext } = path.parse(nombre);
  let libre = nombre;
  for (let i = 2; fs.existsSync(path.join(carpeta, libre)); i++) libre = `${name} ${i}${ext}`;
  return libre;
}

/**
 * La esclusa de carga de una cápsula: una carpeta que se ve desde los dos lados. Lo que se suelta en la app se copia
 * aquí, y la cápsula lo encuentra en la dirección que le da el servidor de carpetas (ver servidor.ts).
 */
export class Esclusa extends EventEmitter<{ cambio: [] }> {
  estado: EstadoEsclusa = { cargas: [], enviando: 0, falla: null, aviso: null };
  private vigia: fs.FSWatcher | null = null;
  private pendiente: NodeJS.Timeout | null = null;
  private repaso: NodeJS.Timeout | null = null;
  private tamanos = new Map<string, number>();

  constructor(readonly carpeta: string) {
    super();
  }

  crear(): void {
    fs.mkdirSync(this.carpeta, { recursive: true });
  }

  vigilar(): void {
    if (this.vigia) return;
    try {
      this.crear();
      this.vigia = fs.watch(this.carpeta, () => this.leerPronto());
      this.vigia.on("error", () => this.dejarDeVigilar());
    } catch {
      this.vigia = null;
    }
    this.leer();
  }

  dejarDeVigilar(): void {
    this.vigia?.close();
    this.vigia = null;
    if (this.pendiente) clearTimeout(this.pendiente);
    if (this.repaso) clearTimeout(this.repaso);
    this.pendiente = null;
    this.repaso = null;
  }

  private leerPronto(): void {
    this.pendiente ??= setTimeout(() => {
      this.pendiente = null;
      this.leer();
    }, 180);
  }

  leer(): void {
    const cargas: Carga[] = [];
    const tamanos = new Map<string, number>();
    let creciendo = false;
    let entradas: fs.Dirent[] = [];
    try {
      entradas = fs.readdirSync(this.carpeta, { withFileTypes: true });
    } catch {
      entradas = [];
    }
    for (const entrada of entradas) {
      if (entrada.name.startsWith(".") || (!entrada.isFile() && !entrada.isDirectory())) continue;
      try {
        const datos = fs.statSync(path.join(this.carpeta, entrada.name));
        const antes = this.tamanos.get(entrada.name);
        const llegando = entrada.isFile() && antes !== undefined && antes !== datos.size;
        tamanos.set(entrada.name, datos.size);
        creciendo ||= llegando || antes === undefined;
        cargas.push({ nombre: entrada.name, bytes: datos.size, esCarpeta: entrada.isDirectory(), fecha: datos.mtimeMs, llegando });
      } catch {
        // Se borró mientras se leía.
      }
    }
    cargas.sort((a, b) => b.fecha - a.fecha);
    this.tamanos = tamanos;
    if (JSON.stringify(cargas) !== JSON.stringify(this.estado.cargas)) {
      this.estado = { ...this.estado, cargas };
      this.emit("cambio");
    }
    // Un archivo que crece se vuelve a mirar hasta que se queda quieto.
    if (creciendo && this.vigia) {
      if (this.repaso) clearTimeout(this.repaso);
      this.repaso = setTimeout(() => this.leer(), 900);
    }
  }

  private poner(cambios: Partial<EstadoEsclusa>): void {
    this.estado = { ...this.estado, ...cambios };
    this.emit("cambio");
  }

  /** Copia archivos o carpetas de la computadora a la esclusa. */
  async enviar(rutas: string[]): Promise<void> {
    this.crear();
    this.poner({ enviando: this.estado.enviando + rutas.length, falla: null, aviso: null });
    let copiadas = 0;
    let ultima = "";
    for (const ruta of rutas) {
      const temporal = path.join(this.carpeta, `${A_MEDIAS}${process.pid}-${Date.now()}`);
      try {
        const origen = path.resolve(ruta);
        if (this.carpeta === origen || this.carpeta.startsWith(origen + path.sep)) {
          throw new Error(t("esa carpeta contiene a la propia esclusa", "that folder contains the airlock itself"));
        }
        if (path.dirname(origen) === this.carpeta) continue;
        await fs.promises.cp(origen, temporal, { recursive: true, mode: fs.constants.COPYFILE_FICLONE, preserveTimestamps: true });
        ultima = nombreLibre(this.carpeta, path.basename(origen));
        fs.renameSync(temporal, path.join(this.carpeta, ultima));
        copiadas += 1;
      } catch (error) {
        fs.rmSync(temporal, { recursive: true, force: true });
        this.poner({
          falla: t(`No pude enviar «${path.basename(ruta)}»: `, `Couldn't send “${path.basename(ruta)}”: `) + (error as Error).message,
        });
      } finally {
        this.poner({ enviando: this.estado.enviando - 1 });
      }
    }
    if (copiadas > 0) {
      this.poner({
        aviso: copiadas === 1
          ? t(`«${ultima}» ya está en la esclusa.`, `“${ultima}” is in the airlock now.`)
          : t(`${copiadas} archivos ya están en la esclusa.`, `${copiadas} files are in the airlock now.`),
      });
    }
    this.leer();
  }

  olvidar(): void {
    this.poner({ falla: null, aviso: null });
  }

  /** La ruta de una carga de la lista, solo si de verdad está directamente en la esclusa. */
  ruta(nombre: string): string | null {
    if (!nombre || nombre !== path.basename(nombre) || nombre.startsWith(".")) return null;
    const ruta = path.join(this.carpeta, nombre);
    return fs.existsSync(ruta) ? ruta : null;
  }

  async vaciar(): Promise<void> {
    for (const carga of this.estado.cargas) await this.quitar(carga.nombre);
    this.poner({ aviso: null });
  }

  async quitar(nombre: string): Promise<void> {
    const ruta = this.ruta(nombre);
    if (!ruta) return;
    try {
      await shell.trashItem(ruta);
    } catch (error) {
      this.poner({ falla: (error as Error).message });
    }
    this.leer();
  }
}

import { type BrowserWindow, clipboard, dialog, type OpenDialogOptions, shell } from "electron";
import { spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import type { Acciones, Estado } from "../comun/tipos.ts";
import { activarHipervisor, revisarAceleracion } from "./aceleracion.ts";
import type { Actualizador } from "./actualizador.ts";
import * as ajustes from "./ajustes.ts";
import type { AndromedaLinux } from "./andromeda-linux.ts";
import type { Biblioteca } from "./biblioteca.ts";
import { revisarDestino } from "./discos.ts";
import { Falla, t } from "./idioma.ts";
import { Mision } from "./mision.ts";
import { enWindows } from "./rutas.ts";

interface Partes {
  biblioteca: Biblioteca;
  linux: AndromedaLinux;
  actualizador: Actualizador;
  estado: () => Estado;
  avisar: () => void;
  ventana: () => BrowserWindow | null;
}

/** Igual que Acciones, pero cada una puede tardar. */
type Tardadas = { [A in keyof Acciones]: (...datos: Parameters<Acciones[A]>) => ReturnType<Acciones[A]> | Promise<ReturnType<Acciones[A]>> };

/** Las páginas que la app puede abrir en el navegador. */
const ENLACES = [
  /^https:\/\/github\.com\/andrefgv97\//,
  /^https:\/\/www\.microsoft\.com\/software-download\/windows11/,
  /^https:\/\/fedorapeople\.org\/groups\/virt\/virtio-win\//,
];

export function crearAcciones({ biblioteca: b, linux, actualizador, estado, avisar, ventana }: Partes): Tardadas {
  const elegirVarios = async (opciones: OpenDialogOptions): Promise<string[]> => {
    const w = ventana();
    const { canceled, filePaths } = await (w ? dialog.showOpenDialog(w, opciones) : dialog.showOpenDialog(opciones));
    return canceled ? [] : filePaths;
  };
  const elegir = async (opciones: OpenDialogOptions): Promise<string | null> => (await elegirVarios(opciones))[0] ?? null;

  return {
    estado,
    fijarAjustes(cambios) {
      ajustes.fijarAjustes(cambios);
      avisar();
    },
    quitarArranqueSeguro() {
      ajustes.quitarArranqueSeguro();
      avisar();
    },

    borrador: (sistema) => b.borrador(sistema),
    crear: (config, destino) => b.crear(config, destino),
    actualizar: (config) => b.actualizar(config),
    eliminar: (id) => b.eliminar(id),
    duplicar: (id) => b.duplicar(id),
    async exportar(id) {
      const carpeta = await elegir({
        title: t("Elige la carpeta donde se guardará una copia de la cápsula", "Choose the folder where a copy of the capsule will be saved"),
        buttonLabel: t("Exportar aquí", "Export here"),
        properties: ["openDirectory", "createDirectory"],
      });
      if (carpeta) await b.exportar(id, carpeta);
    },
    async importar() {
      const carpeta = await elegir({
        title: t("Elige una carpeta .capsula", "Choose a .capsula folder"),
        buttonLabel: t("Importar", "Import"),
        properties: ["openDirectory"],
      });
      if (!carpeta) return null;
      const { config, deMac, yaEsta } = await b.reconocer(carpeta);
      if (yaEsta) return yaEsta;
      // La cápsula de un disco que no se encontraba (o que se movió) se vuelve a enlazar sin preguntar.
      const conocida = estado().capsulas.find((c) => c.config.id === config.id);
      if (conocida?.desconectada && !deMac) return b.enlazar(carpeta, config);
      const botones = deMac
        ? [t("Convertirla y copiarla", "Convert and copy it"), t("Cancelar", "Cancel")]
        : [t("Copiarla a esta computadora", "Copy it to this computer"), t("Usarla desde ahí", "Use it from there"), t("Cancelar", "Cancel")];
      const { response } = await dialog.showMessageBox(ventana()!, {
        type: "question",
        title: "Andromeda Capsule",
        message: t(`¿Cómo agrego «${config.nombre}»?`, `How should I add “${config.nombre}”?`),
        detail: deMac
          ? t("Es una cápsula de Mac. La app hace una copia con el disco convertido; la original no se toca. Solo arrancan aquí las que se hicieron en un Mac con Intel: las de Apple Silicon son para otro tipo de procesador.",
              "It's a Mac capsule. The app makes a copy with the disk converted; the original isn't touched. Only those made on an Intel Mac start here: Apple silicon ones are for another kind of processor.")
          : t("Puedes usarla desde donde está, por ejemplo desde tu disco externo, o copiarla a esta computadora.",
              "You can use it where it is, for example from your external disk, or copy it to this computer."),
        buttons: botones,
        defaultId: 0,
        cancelId: botones.length - 1,
        noLink: true,
      });
      if (response === botones.length - 1) return null;
      return !deMac && response === 1 ? b.enlazar(carpeta, config) : b.copiarAdentro(carpeta, config, deMac);
    },
    mostrar(id) {
      const { carpeta } = b.registro(id);
      if (fs.existsSync(carpeta)) shell.showItemInFolder(carpeta);
    },
    buscarDiscos: () => b.buscarDiscos(),
    revisarDestino: (carpeta, discoGB) => revisarDestino(carpeta, discoGB),

    tomarInstantanea: (id, nombre) => b.tomarInstantanea(id, nombre),
    restaurarInstantanea: (id, foto) => b.restaurarInstantanea(id, foto),
    borrarInstantanea: (id, foto) => b.borrarInstantanea(id, foto),

    lanzar: (id) => b.lanzar(id),
    pausar: (id) => b.mision(id).pausar(),
    reanudar: (id) => b.mision(id).reanudar(),
    apagar: (id) => b.mision(id).apagar(),
    suspender: (id) => b.mision(id).suspender(),
    abortar: (id) => b.mision(id).abortar(),
    descartarEstado: (id) => b.descartarEstado(id),
    fijarGlobo: (id, mb) => b.mision(id).fijarGlobo(mb),
    valvula: (id, automatica) => b.mision(id).fijarValvula(automatica),
    cambiarISO: (id, ruta) => b.cambiarISO(id, ruta),
    olvidarAviso: (id) => b.olvidarAviso(id),
    mostrarRegistro(id) {
      const archivo = Mision.registro(id);
      if (!fs.existsSync(archivo)) throw new Falla(t("Todavía no hay registro: la cápsula no ha despegado.", "There's no log yet: the capsule hasn't launched."));
      shell.showItemInFolder(archivo);
    },

    enviarArchivos: (id, rutas) => b.registro(id).esclusa.enviar(rutas.filter((x) => typeof x === "string" && path.isAbsolute(x))),
    async abrirEsclusa(id) {
      const { esclusa } = b.registro(id);
      esclusa.crear();
      const error = await shell.openPath(esclusa.carpeta);
      if (error) throw new Falla(error);
    },
    vaciarEsclusa: (id) => b.registro(id).esclusa.vaciar(),
    mostrarCarga(id, nombre) {
      const ruta = b.registro(id).esclusa.ruta(nombre);
      if (ruta) shell.showItemInFolder(ruta);
    },
    olvidarEsclusa: (id) => b.registro(id).esclusa.olvidar(),

    elegirISO: () => elegir({
      title: t("Elige la imagen ISO del sistema", "Choose the system's ISO image"),
      filters: [{ name: "ISO", extensions: ["iso", "img"] }, { name: t("Todos los archivos", "All files"), extensions: ["*"] }],
      properties: ["openFile"],
    }),
    elegirArchivos: () => elegirVarios({
      title: t("Elige los archivos que irán a la esclusa", "Choose the files that will go to the airlock"),
      buttonLabel: t("Mandar a la esclusa", "Send to the airlock"),
      properties: ["openFile", "multiSelections"],
    }),
    elegirCarpeta: () => elegir({
      title: t("Elige la carpeta que verá la cápsula", "Choose the folder the capsule will see"),
      buttonLabel: t("Compartir", "Share"),
      properties: ["openDirectory", "createDirectory"],
    }),
    elegirDestino: () => elegir({
      title: t("Elige el disco o la carpeta donde vivirá la cápsula", "Choose the disk or folder where the capsule will live"),
      buttonLabel: t("Guardar aquí", "Store here"),
      properties: ["openDirectory", "createDirectory"],
    }),
    abrirEnlace(url) {
      if (ENLACES.some((x) => x.test(url))) void shell.openExternal(url);
    },
    copiar: (texto) => clipboard.writeText(texto),
    leerPortapapeles: () => clipboard.readText(),

    async revisarAceleracion() {
      b.aceleracion = { tipo: "revisando" };
      avisar();
      b.aceleracion = (await revisarAceleracion()).aceleracion;
      avisar();
    },
    async activarHipervisor() {
      if (!enWindows) return;
      const error = await activarHipervisor();
      if (error) throw new Falla(error);
      b.aceleracion = { tipo: "falta", causa: "reiniciar", detalle: "" };
      avisar();
    },
    async reiniciarComputadora() {
      if (!enWindows) return;
      if (b.enOrbita.length > 0) throw new Falla(t("Apaga primero las cápsulas en órbita.", "Shut down the capsules in orbit first."));
      const { response } = await dialog.showMessageBox(ventana()!, {
        type: "question",
        title: "Andromeda Capsule",
        message: t("¿Reiniciar la computadora ahora?", "Restart the computer now?"),
        detail: t("Guarda antes lo que tengas abierto en otros programas.", "Save anything you have open in other programs first."),
        buttons: [t("Cancelar", "Cancel"), t("Reiniciar", "Restart")],
        defaultId: 1,
        cancelId: 0,
        noLink: true,
      });
      if (response === 1) spawn(path.join(process.env.SystemRoot ?? "C:\\Windows", "System32", "shutdown.exe"), ["/r", "/t", "0"], { windowsHide: true });
    },

    revisarLinux: () => linux.revisar(),
    descargarLinux(capsula) {
      // La descarga sigue por su cuenta: su avance llega con el estado.
      void linux.descargar(capsula);
    },
    cancelarLinux: () => linux.cancelarDescarga(),

    buscarActualizacion: () => actualizador.buscar(true),
    descargarActualizacion: () => actualizador.descargar(),
    instalarActualizacion() {
      if (b.enOrbita.length > 0) throw new Falla(t("Apaga o suspende las cápsulas en órbita antes de actualizar.", "Shut down or suspend the capsules in orbit before updating."));
      actualizador.instalar();
    },
  };
}

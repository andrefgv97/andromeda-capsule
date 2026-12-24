import { app, BrowserWindow, dialog, ipcMain, Menu, MessageChannelMain, nativeImage, nativeTheme, net, protocol, session, utilityProcess, type UtilityProcess, type WebFrameMain } from "electron";
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { setTimeout as esperar } from "node:timers/promises";
import type { Accion, Estado } from "../comun/tipos.ts";
import { revisarAceleracion } from "./aceleracion.ts";
import { crearAcciones } from "./acciones.ts";
import { Actualizador } from "./actualizador.ts";
import { ajustes, arranqueSano, arranqueSeguro, cargarAjustes } from "./ajustes.ts";
import { AndromedaLinux } from "./andromeda-linux.ts";
import { Biblioteca } from "./biblioteca.ts";
import { Falla, t } from "./idioma.ts";
import { datos, enWindows, escribirEntero, leerJSON, prepararCarpetas, recurso } from "./rutas.ts";

const ORIGEN = "capsula://app";
const prueba = process.env.ANDROMEDA_CAPSULE_PRUEBA === "1";

// Cada carpeta de datos tiene su propia app abierta: las pruebas no chocan con la de la persona.
if (process.env.ANDROMEDA_CAPSULE_DATOS) app.setPath("userData", path.join(datos, "navegador"));
if (!app.requestSingleInstanceLock()) app.exit(0);

protocol.registerSchemesAsPrivileged([{ scheme: "capsula", privileges: { standard: true, secure: true, supportFetchAPI: true, codeCache: true } }]);
app.setAppUserModelId("com.andromedaphantom.capsule");
Menu.setApplicationMenu(null);

let ventana: BrowserWindow | null = null;
let biblioteca: Biblioteca;
let linux: AndromedaLinux;
let actualizador: Actualizador;
let puente: UtilityProcess | null = null;
let salir = false;

// MARK: Estado

function estado(): Estado {
  return {
    version: app.getVersion(),
    plataforma: enWindows ? "win32" : "linux",
    prueba,
    ajustes,
    arranqueSeguro,
    capsulas: biblioteca.vista(),
    equipo: biblioteca.equipo,
    aceleracion: biblioteca.aceleracion,
    linux: linux.estado,
    actualizacion: actualizador.estado,
    trabajando: biblioteca.trabajando,
  };
}

let envioPendiente = false;

/** Manda el estado a la ventana; muchos cambios seguidos van en un solo envío. */
function avisar(): void {
  if (envioPendiente) return;
  envioPendiente = true;
  setTimeout(() => {
    envioPendiente = false;
    if (ventana && !ventana.isDestroyed()) ventana.webContents.send("estado", estado());
  }, 30);
}

function mostrarFalla(error: unknown): void {
  const mensaje = error instanceof Error ? error.message : String(error);
  if (ventana && !ventana.isDestroyed()) ventana.webContents.send("falla", mensaje);
}

// MARK: Ventana

interface Marco {
  x?: number;
  y?: number;
  width: number;
  height: number;
  maximizada?: boolean;
}

const archivoVentana = path.join(datos, "ventana.json");

function crearVentana(): void {
  const guardado = prueba ? null : leerJSON<Marco>(archivoVentana);
  ventana = new BrowserWindow({
    width: guardado?.width ?? 1360,
    height: guardado?.height ?? 880,
    ...(guardado?.x !== undefined && guardado.y !== undefined ? { x: guardado.x, y: guardado.y } : {}),
    minWidth: 1000,
    minHeight: 660,
    title: "Andromeda Capsule",
    backgroundColor: "#0c1214",
    show: false,
    icon: enWindows ? undefined : nativeImage.createFromPath(recurso("icono.png")),
    titleBarStyle: "hidden",
    titleBarOverlay: { color: "#00000000", symbolColor: "#eae6d8", height: 38 },
    webPreferences: {
      preload: path.join(__dirname, "precarga.js"),
      contextIsolation: true,
      sandbox: true,
      nodeIntegration: false,
      spellcheck: false,
      // La pantalla de la cápsula sigue viva aunque la ventana quede detrás de otra.
      backgroundThrottling: false,
      autoplayPolicy: "no-user-gesture-required",
    },
  });
  const w = ventana;
  if (guardado?.maximizada) w.maximize();
  w.once("ready-to-show", () => w.show());
  w.webContents.setWindowOpenHandler(() => ({ action: "deny" }));
  w.webContents.on("will-navigate", (evento) => evento.preventDefault());
  w.webContents.on("render-process-gone", (_, detalle) => {
    if (detalle.reason !== "clean-exit") w.webContents.reload();
  });
  w.on("close", (evento) => {
    if (!salir && biblioteca.enOrbita.length > 0) {
      evento.preventDefault();
      void preguntarAntesDeSalir();
      return;
    }
    if (!prueba) escribirEntero(archivoVentana, JSON.stringify({ ...w.getNormalBounds(), maximizada: w.isMaximized() } satisfies Marco));
  });
  w.on("closed", () => {
    ventana = null;
  });
  void w.loadURL(`${ORIGEN}/index.html`);
}

let preguntando = false;

/** Cerrar la app apaga las cápsulas de golpe: antes se pregunta qué hacer con ellas. */
async function preguntarAntesDeSalir(): Promise<void> {
  if (preguntando || !ventana) return;
  preguntando = true;
  try {
    const misiones = biblioteca.enOrbita;
    const sePuedeSuspender = misiones.every((m) => m.sinSuspender === null);
    const botones = [
      t("Cancelar", "Cancel"),
      ...(sePuedeSuspender ? [t("Suspender y salir", "Suspend and quit")] : []),
      t("Apagar y salir", "Shut down and quit"),
      t("Cortar la corriente y salir", "Cut the power and quit"),
    ];
    const { response } = await dialog.showMessageBox(ventana, {
      type: "warning",
      title: "Andromeda Capsule",
      message: misiones.length === 1
        ? t(`«${misiones[0]!.config.nombre}» está en órbita`, `“${misiones[0]!.config.nombre}” is in orbit`)
        : t(`Hay ${misiones.length} cápsulas en órbita`, `${misiones.length} capsules are in orbit`),
      detail: t("La app tiene que estar abierta para que sigan encendidas. Si les cortas la corriente, se pierde lo que no se haya guardado dentro.",
        "The app has to stay open to keep them running. If you cut their power, anything unsaved inside is lost."),
      buttons: botones,
      defaultId: 1,
      cancelId: 0,
      noLink: true,
    });
    if (response === 0) return;
    if (response === botones.length - 1) {
      for (const m of misiones) m.abortar();
    } else {
      const suspender = sePuedeSuspender && response === 1;
      biblioteca.trabajando = suspender
        ? t("Guardando la memoria de las cápsulas…", "Saving the capsules' memory…")
        : t("Esperando a que las cápsulas se apaguen…", "Waiting for the capsules to shut down…");
      avisar();
      if (suspender) await Promise.all(misiones.map((m) => m.suspender()));
      else for (const m of misiones) await m.reanudar().then(() => m.apagar());
    }
    const limite = Date.now() + 120_000;
    while (biblioteca.enOrbita.length > 0 && Date.now() < limite) await esperar(250);
    biblioteca.trabajando = null;
    if (biblioteca.enOrbita.length > 0) {
      avisar();
      mostrarFalla(t("Una cápsula sigue encendida. Revisa su pantalla: quizá te pide confirmar el apagado.",
        "A capsule is still on. Check its screen: it may be asking you to confirm the shutdown."));
      return;
    }
    salir = true;
    app.quit();
  } finally {
    preguntando = false;
  }
}

// MARK: Interfaz

const tipos: Record<string, string> = {
  ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8",
  ".woff2": "font/woff2", ".wav": "audio/wav", ".png": "image/png", ".svg": "image/svg+xml",
};

const POLITICA = "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data: blob:; font-src 'self'; media-src 'self'; "
  + "worker-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";

function servirInterfaz(): void {
  const raiz = path.join(__dirname, "interfaz");
  protocol.handle("capsula", async (pedido) => {
    const url = new URL(pedido.url);
    const ruta = path.normalize(path.join(raiz, decodeURIComponent(url.pathname)));
    if (url.host !== "app" || !ruta.startsWith(raiz + path.sep)) return new Response(null, { status: 404 });
    try {
      const archivo = await net.fetch(pathToFileURL(ruta).href);
      return new Response(archivo.body, {
        headers: {
          "Content-Type": tipos[path.extname(ruta)] ?? "application/octet-stream",
          "Content-Security-Policy": POLITICA,
          "X-Content-Type-Options": "nosniff",
        },
      });
    } catch {
      return new Response(null, { status: 404 });
    }
  });
}

/** Solo la interfaz de la app puede pedir cosas. */
const esLaInterfaz = (marco: WebFrameMain | null) => marco !== null && marco === ventana?.webContents.mainFrame && marco.url.startsWith(`${ORIGEN}/`);

function atenderInterfaz(): void {
  const acciones = crearAcciones({ biblioteca, linux, actualizador, estado, avisar, ventana: () => ventana });
  ipcMain.handle("accion", async (evento, nombre: Accion, lista: unknown[]) => {
    if (!esLaInterfaz(evento.senderFrame) || !Object.hasOwn(acciones, nombre)) return { falla: "?" };
    try {
      return { valor: await (acciones[nombre] as (...x: unknown[]) => unknown)(...lista) };
    } catch (error) {
      if (!(error instanceof Falla)) console.error(nombre, error);
      return { falla: error instanceof Error ? error.message : String(error) };
    }
  });
  ipcMain.on("pantalla", (evento, id: string, clave: number) => {
    if (!esLaInterfaz(evento.senderFrame)) return;
    const puerta = biblioteca.enOrbita.find((m) => m.config.id === id)?.puerta;
    if (!puerta) return;
    if (!puente) {
      puente = utilityProcess.fork(path.join(__dirname, "puente.js"), [], { serviceName: "Pantallas de Andromeda Capsule" });
      puente.on("exit", () => (puente = null));
    }
    const { port1, port2 } = new MessageChannelMain();
    puente.postMessage(puerta, [port1]);
    evento.senderFrame!.postMessage("pantalla", clave, [port2]);
  });
  ipcMain.on("arrastrar", (evento, id: string, nombre: string) => {
    if (!esLaInterfaz(evento.senderFrame)) return;
    const ruta = biblioteca.registro(id).esclusa.ruta(nombre);
    if (ruta) evento.sender.startDrag({ file: ruta, icon: nativeImage.createFromPath(recurso("carga.png")) });
  });
  ipcMain.on("colorVentana", (evento, fondo: string, simbolos: string, oscuro: boolean) => {
    if (!esLaInterfaz(evento.senderFrame) || !ventana) return;
    nativeTheme.themeSource = oscuro ? "dark" : "light";
    ventana.setBackgroundColor(fondo);
    ventana.setTitleBarOverlay({ color: "#00000000", symbolColor: simbolos, height: 38 });
  });
}

// MARK: Arranque

app.on("second-instance", () => {
  if (!ventana) return;
  if (ventana.isMinimized()) ventana.restore();
  ventana.focus();
});

app.on("window-all-closed", () => app.quit());
app.on("before-quit", (evento) => {
  if (!salir && biblioteca?.enOrbita.length > 0) {
    evento.preventDefault();
    void preguntarAntesDeSalir();
  }
});
app.on("will-quit", () => {
  for (const m of biblioteca?.enOrbita ?? []) m.abortar();
  arranqueSano();
});

void app.whenReady().then(async () => {
  prepararCarpetas();
  cargarAjustes();
  const agente = `AndromedaCapsule/${app.getVersion()} (${enWindows ? "Windows" : "Linux"})`;
  biblioteca = new Biblioteca();
  linux = new AndromedaLinux(agente, () => biblioteca.isosEnUso());
  actualizador = new Actualizador();
  biblioteca.on("cambio", avisar);
  biblioteca.on("sonido", (sonido) => ventana?.webContents.send("sonido", sonido));
  linux.on("cambio", avisar);
  linux.on("lista", (iso, capsula) => {
    if (capsula) biblioteca.conectarISO(capsula, iso);
  });
  actualizador.on("cambio", avisar);

  const permitidos = new Set(["fullscreen", "keyboardLock", "pointerLock", "clipboard-sanitized-write"]);
  session.defaultSession.setPermissionRequestHandler((contenido, permiso, responder) =>
    responder(contenido === ventana?.webContents && permitidos.has(permiso)));
  session.defaultSession.setPermissionCheckHandler((contenido, permiso) => contenido === ventana?.webContents && permitidos.has(permiso));

  servirInterfaz();
  atenderInterfaz();
  crearVentana();
  if (!prueba) actualizador.arrancar();

  const { aceleracion, nucleos } = await revisarAceleracion().catch((error: Error) => ({
    aceleracion: { tipo: "falta" as const, causa: "desconocida" as const, detalle: error.message }, nucleos: null,
  }));
  biblioteca.aceleracion = aceleracion;
  if (nucleos) biblioteca.equipo.nucleos = Math.min(nucleos, biblioteca.equipo.hilos);
  avisar();
});

process.on("uncaughtException", (error) => {
  console.error(error);
  try {
    fs.appendFileSync(path.join(datos, "Registros", "app.log"), `${new Date().toISOString()} ${error.stack ?? error.message}\n`);
  } catch {
    // Sin dónde escribir, al menos salió por la consola.
  }
  mostrarFalla(error);
});



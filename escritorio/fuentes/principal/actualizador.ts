import { app } from "electron";
import { EventEmitter } from "node:events";
import { autoUpdater } from "electron-updater";
import type { EstadoActualizacion } from "../comun/tipos.ts";
import { ajustes } from "./ajustes.ts";
import { t } from "./idioma.ts";

const CADA = 6 * 3600 * 1000;

/** Busca versiones nuevas en las Releases de GitHub, las baja, y cambia la app por la nueva al cerrarla o al momento. */
export class Actualizador extends EventEmitter<{ cambio: [] }> {
  private manual = false;
  /** Solo se puede actualizar una app instalada (o el AppImage). */
  private readonly sePuede = app.isPackaged;
  estado: EstadoActualizacion = {
    fase: "quieto", version: null, porcentaje: 0, mensaje: null,
    // Los paquetes .deb y .rpm piden la contraseña de administrador: esos se instalan solo al pulsar el botón.
    alCerrar: process.platform === "win32" || Boolean(process.env.APPIMAGE),
  };

  constructor() {
    super();
    if (!this.sePuede) return;
    autoUpdater.autoDownload = false;
    autoUpdater.logger = null;
    autoUpdater.on("update-not-available", () => this.poner({ fase: "alDia", mensaje: null }));
    autoUpdater.on("update-available", (info) => {
      this.poner({ fase: "disponible", version: info.version, mensaje: null });
      if (ajustes.actualizarSola) this.descargar();
    });
    autoUpdater.on("download-progress", (p) => this.poner({ fase: "descargando", porcentaje: Math.floor(p.percent) }));
    autoUpdater.on("update-downloaded", (info) => this.poner({ fase: "lista", version: info.version, porcentaje: 100, mensaje: null }));
    autoUpdater.on("error", (error) => this.fallar(error));
  }

  private poner(cambios: Partial<EstadoActualizacion>): void {
    this.estado = { ...this.estado, ...cambios };
    this.emit("cambio");
  }

  private fallar(error: Error): void {
    if (this.estado.fase === "lista") return;
    // Una versión recién publicada tarda unos minutos en tener todos sus archivos: sin aviso, si nadie preguntó.
    if (!this.manual && this.estado.fase !== "descargando") {
      this.poner({ fase: "quieto", mensaje: null });
      return;
    }
    const sinRed = /net::|ENOTFOUND|ECONN|ETIMEDOUT|EAI_AGAIN/i.test(error.message);
    const sinArchivos = /404|latest.*\.yml/i.test(error.message);
    this.poner({
      fase: "falla",
      mensaje: sinRed
        ? t("No pude conectarme con GitHub.", "Couldn't reach GitHub.")
        : sinArchivos
          ? t("GitHub todavía no tiene lista la versión para esta computadora.", "GitHub doesn't have this computer's version ready yet.")
          : t("No se pudo actualizar: ", "Couldn't update: ") + (error.message.split("\n")[0] ?? "").slice(0, 160),
    });
  }

  arrancar(): void {
    if (!this.sePuede) return;
    const revisar = () => {
      if (ajustes.actualizarSola) this.buscar(false);
    };
    setTimeout(revisar, 4000);
    setInterval(revisar, CADA).unref();
  }

  buscar(manual: boolean): void {
    this.manual = manual;
    if (!this.sePuede) {
      if (manual) this.poner({ fase: "falla", mensaje: t("Esta copia no está instalada: se actualiza a mano.", "This copy isn't installed: update it by hand.") });
      return;
    }
    if (this.estado.fase === "buscando" || this.estado.fase === "descargando" || this.estado.fase === "lista") return;
    this.poner({ fase: "buscando", mensaje: null });
    autoUpdater.checkForUpdates().catch(() => {});
  }

  descargar(): void {
    if (this.estado.fase !== "disponible" && this.estado.fase !== "falla") return;
    autoUpdater.autoInstallOnAppQuit = this.estado.alCerrar;
    this.poner({ fase: "descargando", porcentaje: 0, mensaje: null });
    autoUpdater.downloadUpdate().catch(() => {});
  }

  /** Cierra la app y la abre ya actualizada. */
  instalar(): void {
    if (this.estado.fase === "lista") autoUpdater.quitAndInstall(true, true);
  }
}

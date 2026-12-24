// Lo justo de Electron para probar los módulos del proceso principal con Node.
import os from "node:os";

export const app = {
  isPackaged: false,
  getAppPath: () => process.cwd(),
  getVersion: () => "0.0.0",
  getLocale: () => "es",
  getPreferredSystemLanguages: () => ["es-MX"],
  getPath: () => os.tmpdir(),
};
export const shell = { trashItem: async () => {}, showItemInFolder: () => {}, openPath: async () => "" };
export const net = { fetch: globalThis.fetch };
export const clipboard = {};
export const dialog = {};

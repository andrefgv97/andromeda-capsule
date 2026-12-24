// Junta cada prueba con el código que prueba (y un Electron de mentira) y las corre con Node.
import { build } from "esbuild";
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";

const salida = path.resolve("salida-pruebas");
fs.rmSync(salida, { recursive: true, force: true });
const pruebas = fs.readdirSync("pruebas").filter((x) => x.endsWith(".prueba.ts"));
await build({
  entryPoints: pruebas.map((x) => path.join("pruebas", x)),
  outdir: salida, outExtension: { ".js": ".cjs" }, bundle: true, platform: "node", format: "cjs", target: "node22", logLevel: "warning",
  alias: { electron: path.resolve("pruebas/electron-falso.ts") },
});
const { status } = spawnSync(process.execPath, ["--test", ...pruebas.map((x) => path.join(salida, x.replace(/\.ts$/, ".cjs")))], { stdio: "inherit" });
fs.rmSync(salida, { recursive: true, force: true });
process.exit(status ?? 1);

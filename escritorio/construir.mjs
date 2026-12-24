// Arma la app en salida/: el proceso principal, la precarga, el puente de las pantallas y la interfaz.
import { build } from "esbuild";
import fs from "node:fs";
import path from "node:path";

const vigilar = process.argv.includes("--desarrollo");
const salida = path.resolve("salida");
fs.rmSync(salida, { recursive: true, force: true });

const comun = { bundle: true, sourcemap: vigilar ? "inline" : false, minify: !vigilar, legalComments: "none", logLevel: "warning", charset: "utf8" };
const nodo = { ...comun, platform: "node", format: "cjs", target: "node24", external: ["electron"] };
const web = { ...comun, platform: "browser", format: "esm", target: "chrome140", jsx: "automatic", jsxImportSource: "preact" };

await Promise.all([
  build({ ...nodo, entryPoints: { principal: "fuentes/principal/index.ts", puente: "fuentes/puente/index.ts", "iso-trabajador": "fuentes/principal/iso-trabajador.ts" }, outdir: salida }),
  build({ ...nodo, entryPoints: { precarga: "fuentes/precarga/index.ts" }, outdir: salida }),
  build({
    ...web,
    entryPoints: { app: "fuentes/interfaz/app.tsx", pantalla: "fuentes/interfaz/pantalla/trabajador.ts" },
    outdir: path.join(salida, "interfaz"),
    loader: { ".woff2": "file", ".woff": "empty" },
    assetNames: "letras/[name]",
  }),
]);

for (const archivo of ["index.html"]) fs.copyFileSync(path.join("fuentes/interfaz", archivo), path.join(salida, "interfaz", archivo));
fs.mkdirSync(path.join(salida, "interfaz", "sonidos"), { recursive: true });
for (const sonido of ["palanca", "quindar-inicio", "quindar-fin"]) {
  fs.copyFileSync(path.join("..", "Recursos", `${sonido}.wav`), path.join(salida, "interfaz", "sonidos", `${sonido}.wav`));
}

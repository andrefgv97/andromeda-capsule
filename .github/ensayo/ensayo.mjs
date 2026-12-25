import { createRequire } from "node:module";
import { execFileSync } from "node:child_process";
import path from "node:path";
import { setTimeout as esperar } from "node:timers/promises";
const { _electron } = createRequire(path.resolve("escritorio/package.json"))("playwright");
const instalada = process.argv[2];
const version = () => { try { return execFileSync("powershell", ["-NoProfile", "-Command", `(Get-Item '${instalada}').VersionInfo.ProductVersion`]).toString().trim(); } catch { return "no está"; } };
const abrir = () => _electron.launch({ executablePath: instalada, env: { ...process.env, ANDROMEDA_CAPSULE_PRUEBA: "1" }, timeout: 90000 });
console.log("instalada:", version());
let app = await abrir(); let p = await app.firstWindow(); await p.waitForSelector(".sala", { timeout: 60000 });
const estado = () => p.evaluate(() => window.andromeda.pedir("estado"));
console.log("versión de la app:", (await estado()).version);
await p.evaluate(() => window.andromeda.pedir("buscarActualizacion"));
let antes = "";
for (let i = 0; i < 480; i++) { const { actualizacion: a } = await estado(); const t = `${a.fase} ${a.version ?? ""} ${a.mensaje ?? ""}`; if (t !== antes) console.log(t); antes = t; if (a.fase === "lista" || a.fase === "falla") break; await esperar(250); }
await app.close();
for (let i = 0; i < 60; i++) { const v = version(); if (v !== antes) console.log(`${i * 2} s después de cerrar: ${v}`); antes = v; if (v.startsWith("1.15")) break; await esperar(2000); }
await esperar(8000);
app = await abrir(); p = await app.firstWindow(); await p.waitForSelector(".sala", { timeout: 60000 });
const final = (await estado()).version; console.log("versión al abrir otra vez:", final); await app.close();
process.exit(final === "1.15.0" ? 0 : 1);

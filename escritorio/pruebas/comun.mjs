// Lo que comparten las pruebas que manejan la app de verdad: abrirla, pedirle cosas, teclear en una cápsula, tomar
// capturas y llevar la cuenta de lo que salió bien. Cada una se corre así:
//
//   node pruebas/<prueba>.mjs <programa> <carpeta para capturas y registro>
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { setTimeout as esperar } from "node:timers/promises";
import { _electron } from "playwright";

export const [programa, salida] = process.argv.slice(2, 4).map((x) => path.resolve(x));
export const datos = path.resolve(process.env.ANDROMEDA_CAPSULE_DATOS || path.join(os.tmpdir(), "andromeda-prueba"));
fs.mkdirSync(salida, { recursive: true });
fs.mkdirSync(datos, { recursive: true });

const inicio = Date.now();
export const segundos = (desde = inicio) => Math.round((Date.now() - desde) / 1000);
const resultados = [];
export const decir = (texto) => {
  const linea = `[${String(segundos()).padStart(5)} s] ${texto}`;
  console.log(linea);
  fs.appendFileSync(path.join(salida, "prueba.log"), `${linea}\n`);
};

export const app = await _electron.launch({
  executablePath: programa,
  args: process.env.ANDROMEDA_CAPSULE_ARGUMENTOS?.split(" ") ?? [],
  env: { ...process.env, ANDROMEDA_CAPSULE_DATOS: datos, ANDROMEDA_CAPSULE_PRUEBA: "1", LANGUAGE: "es", LANG: "es_MX.UTF-8" },
  timeout: 90_000,
});
export const p = await app.firstWindow();
p.on("pageerror", (e) => decir(`ERROR en la interfaz: ${e.message}`));
p.on("console", (m) => {
  if (m.type() === "error") decir(`consola: ${m.text().slice(0, 300)}`);
});

export const pedir = (accion, ...lista) => p.evaluate(([a, x]) => window.andromeda.pedir(a, ...x), [accion, lista]);
export const estado = () => pedir("estado");
export const foto = async (nombre) => {
  await p.screenshot({ path: path.join(salida, `${nombre}.jpg`), type: "jpeg", quality: 78, timeout: 60_000 })
    .catch((e) => decir(`sin captura ${nombre}: ${e.message.split("\n")[0]}`));
};

/** Espera a que algo se cumpla y devuelve lo que contestó. */
export async function hasta(que, limite, condicion, cada = 500) {
  const desde = Date.now();
  for (;;) {
    const valor = await condicion();
    if (valor) return valor;
    if (Date.now() - desde > limite * 1000) throw new Error(`${que}: no pasó en ${limite} s`);
    await esperar(cada);
  }
}

/** Un paso de la prueba: si falla se anota y se sigue, salvo que lo demás dependa de él. */
export async function paso(nombre, trabajo, indispensable = false) {
  const desde = Date.now();
  try {
    const nota = await trabajo();
    resultados.push({ nombre, bien: true, segundos: segundos(desde), nota: nota ?? "" });
    decir(`BIEN  ${nombre}${nota ? ` — ${nota}` : ""}`);
  } catch (error) {
    resultados.push({ nombre, bien: false, segundos: segundos(desde), nota: error.message });
    decir(`FALLA ${nombre} — ${error.message}`);
    await foto(`falla-${resultados.length}`);
    if (indispensable) throw error;
  }
}

// MARK: La cápsula de la prueba

let id = "";
export const cual = () => id;
export const capsula = async () => (await estado()).capsulas.find((c) => c.config.id === id);
export const enTierra = async () => (await capsula()).estado === "tierra";
export const esclusa = () => path.join(datos, "Capsulas", `${id}.capsula`, "esclusa");

/** Un archivo que la cápsula subió a la esclusa. */
export const llega = (nombre, limite) => hasta(`que la cápsula suba ${nombre}`, limite, () => {
  const ruta = path.join(esclusa(), nombre);
  return fs.existsSync(ruta) && fs.readFileSync(ruta, "utf8");
});

/** Crea la cápsula de la prueba, con hasta 4 procesadores y 8 GB. */
export async function crear(sistema, cambios) {
  const borrador = await pedir("borrador", sistema);
  const { equipo } = await estado();
  id = await pedir("crear", { ...borrador, cpus: Math.min(4, equipo.hilos), memoriaMB: Math.min(8192, equipo.memoriaMaximaMB - 1024), ...cambios }, null);
  await p.waitForSelector(".lanzar");
}

export async function lanzar() {
  await p.click(".lanzar");
  await hasta("llegar a órbita", 60, async () => {
    const c = await capsula();
    if (c.aviso && c.estado === "tierra") throw new Error(c.aviso);
    return c.estado === "orbita";
  });
}

/**
 * Fedora, y las distribuciones que salen de ella, a veces se quedan a medio arranque hasta que alguien pulsa una tecla,
 * sin decirlo (bugzilla.redhat.com/2439826). Si pasa la espera sin señales de vida, esto pulsa Entrar, hasta tres veces.
 */
export function despertador(espera, conVida) {
  const desde = Date.now();
  let veces = 0;
  const destrabar = async () => {
    if (veces === 3 || segundos(desde) < espera + veces * 60 || conVida()) return;
    veces++;
    await foto(`quieta-${veces}`);
    decir("la cápsula no da señales de vida: se pulsa Entrar");
    await enfocar();
    await p.keyboard.press("Enter");
  };
  destrabar.nota = () => (veces ? `; hubo que pulsar Entrar (${veces})` : "");
  return destrabar;
}

/** Los dos primeros pasos de todas las pruebas. */
export async function abrir() {
  await paso("Abrir la app", async () => {
    await p.waitForSelector(".sala", { timeout: 60_000 });
    await app.evaluate(({ BrowserWindow }) => BrowserWindow.getAllWindows()[0].setBounds({ x: 0, y: 0, width: 1600, height: 1000 }));
    // La app abre en el idioma del sistema; la prueba busca los botones en español.
    await pedir("fijarAjustes", { idioma: "es" });
    await esperar(1500);
    await foto("01-abierta");
    const e = await estado();
    return `versión ${e.version}, ${e.equipo.nombre}, ${e.equipo.hilos} hilos, ${e.equipo.memoriaMB} MB`;
  }, true);

  await paso("Encontrar el hipervisor", async () => {
    const e = await hasta("revisar la aceleración", 90, async () => {
      const x = await estado();
      return x.aceleracion.tipo !== "revisando" && x;
    });
    if (e.aceleracion.tipo !== "lista") throw new Error(JSON.stringify(e.aceleracion));
    return e.aceleracion.motor;
  });
}

/** Corre la prueba, guarda los registros de la app, la cierra y termina con 1 si algo falló. */
export async function correr(prueba) {
  let detenida = false;
  try {
    await prueba();
  } catch (error) {
    detenida = true;
    decir(`La prueba se detuvo: ${error.message}`);
  }
  await foto("99-final");
  if (id && !(await enTierra().catch(() => true))) await pedir("abortar", id).catch(() => {});
  const registros = path.join(datos, "Registros");
  for (const x of fs.existsSync(registros) ? fs.readdirSync(registros) : []) fs.copyFileSync(path.join(registros, x), path.join(salida, x));
  fs.writeFileSync(path.join(salida, "resultado.json"), JSON.stringify(resultados, null, 2));
  await Promise.race([app.evaluate(({ app }) => app.exit(0)).catch(() => {}), esperar(5000)]);
  const fallas = resultados.filter((x) => !x.bien);
  decir(`${resultados.length - fallas.length} de ${resultados.length} pasos bien`);
  process.exit(detenida || fallas.length > 0 ? 1 : 0);
}

// MARK: Teclas (distribución de Estados Unidos)

const TECLAS = {};
for (const c of "abcdefghijklmnopqrstuvwxyz") {
  TECLAS[c] = [`Key${c.toUpperCase()}`, false];
  TECLAS[c.toUpperCase()] = [`Key${c.toUpperCase()}`, true];
}
[..."1234567890"].forEach((c, i) => {
  TECLAS[c] = [`Digit${c}`, false];
  TECLAS["!@#$%^&*()"[i]] = [`Digit${c}`, true];
});
for (const [codigo, normal, mayus] of [["Minus", "-", "_"], ["Equal", "=", "+"], ["BracketLeft", "[", "{"], ["BracketRight", "]", "}"],
  ["Backslash", "\\", "|"], ["Semicolon", ";", ":"], ["Quote", "'", '"'], ["Backquote", "`", "~"], ["Comma", ",", "<"], ["Period", ".", ">"], ["Slash", "/", "?"]]) {
  TECLAS[normal] = [codigo, false];
  TECLAS[mayus] = [codigo, true];
}
TECLAS[" "] = ["Space", false];
TECLAS["\n"] = ["Enter", false];

/**
 * Teclea en la cápsula, con los códigos físicos de un teclado de Estados Unidos. A unas 20 letras por segundo: más
 * rápido, KDE a veces deja Mayús puesta donde no va, aunque a la cápsula le lleguen todas las teclas.
 */
export async function escribir(texto, ritmo = 45) {
  for (const c of texto) {
    const [codigo, mayus] = TECLAS[c];
    if (mayus) await p.keyboard.down("ShiftLeft");
    await p.keyboard.press(codigo, { delay: ritmo });
    if (mayus) await p.keyboard.up("ShiftLeft");
    if (ritmo > 45) await esperar(ritmo);
  }
}

export const enfocar = () => p.evaluate(() => document.querySelector(".vidrio").focus());
export { esperar };

// La prueba grande: abre la app ya instalada y hace con ella lo que haría una persona. Recorre los temas, descarga
// Andromeda Linux, la instala en una cápsula (con respuestas automáticas que entrega la esclusa), la enciende y prueba
// el teclado, el portapapeles, los archivos, el globo de RAM, suspender y apagar. La corre GitHub en Windows y en Linux.
//
//   node pruebas/completa.mjs <programa> <carpeta para capturas y registro>
//
// Con PRUEBA_CORTA=1 solo abre la app, busca el hipervisor y enciende una cápsula vacía: sirve para revisar cada
// paquete. Con PRUEBA_SONIDO=<salida de PulseAudio> también escucha si la cápsula suena.
import { execFileSync, spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { setTimeout as esperar } from "node:timers/promises";
import { _electron } from "playwright";

const [programa, salida] = process.argv.slice(2).map((x) => path.resolve(x));
const enWindows = process.platform === "win32";
const corta = process.env.PRUEBA_CORTA === "1";
const datos = path.resolve(process.env.ANDROMEDA_CAPSULE_DATOS ?? path.join(os.tmpdir(), "andromeda-prueba"));
fs.mkdirSync(salida, { recursive: true });
fs.mkdirSync(datos, { recursive: true });

const inicio = Date.now();
const segundos = (desde = inicio) => Math.round((Date.now() - desde) / 1000);
const resultados = [];
const decir = (texto) => {
  const linea = `[${String(segundos()).padStart(5)} s] ${texto}`;
  console.log(linea);
  fs.appendFileSync(path.join(salida, "prueba.log"), `${linea}\n`);
};

const app = await _electron.launch({
  executablePath: programa,
  args: process.env.ANDROMEDA_CAPSULE_ARGUMENTOS?.split(" ") ?? [],
  env: { ...process.env, ANDROMEDA_CAPSULE_DATOS: datos, ANDROMEDA_CAPSULE_PRUEBA: "1", LANGUAGE: "es", LANG: "es_MX.UTF-8" },
  timeout: 90_000,
});
const p = await app.firstWindow();
p.on("pageerror", (e) => decir(`ERROR en la interfaz: ${e.message}`));
p.on("console", (m) => {
  if (m.type() === "error") decir(`consola: ${m.text().slice(0, 300)}`);
});

const pedir = (accion, ...lista) => p.evaluate(([a, x]) => window.andromeda.pedir(a, ...x), [accion, lista]);
const estado = () => pedir("estado");
const foto = async (nombre) => {
  await p.screenshot({ path: path.join(salida, `${nombre}.jpg`), type: "jpeg", quality: 78, timeout: 60_000 }).catch((e) => decir(`sin captura ${nombre}: ${e.message.split("\n")[0]}`));
};

/** Espera a que algo se cumpla y devuelve lo que contestó. */
async function hasta(que, limite, condicion, cada = 500) {
  const desde = Date.now();
  for (;;) {
    const valor = await condicion();
    if (valor) return valor;
    if (Date.now() - desde > limite * 1000) throw new Error(`${que}: no pasó en ${limite} s`);
    await esperar(cada);
  }
}

/** Un paso de la prueba: si falla se anota y se sigue, salvo que lo demás dependa de él. */
async function paso(nombre, trabajo, indispensable = false) {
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

// MARK: Teclas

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

async function escribir(texto, ritmo = 20) {
  for (const c of texto) {
    const [codigo, mayus] = TECLAS[c];
    if (mayus) await p.keyboard.down("ShiftLeft");
    await p.keyboard.press(codigo, { delay: ritmo });
    if (mayus) await p.keyboard.up("ShiftLeft");
    if (ritmo > 20) await esperar(ritmo);
  }
}

const enfocar = () => p.evaluate(() => document.querySelector(".vidrio").focus());

// MARK: La sala de control

let id = "";
const capsula = async () => (await estado()).capsulas.find((c) => c.config.id === id);
const enTierra = async () => (await capsula()).estado === "tierra";
const esclusa = () => path.join(datos, "Capsulas", `${id}.capsula`, "esclusa");
/** Un archivo que la cápsula subió a la esclusa. */
const llega = (nombre, limite) => hasta(`que la cápsula suba ${nombre}`, limite, () => {
  const ruta = path.join(esclusa(), nombre);
  return fs.existsSync(ruta) && fs.readFileSync(ruta, "utf8");
});

async function todo() {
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

  await paso("Crear una cápsula", async () => {
    const borrador = await pedir("borrador", "linux");
    const { equipo } = await estado();
    id = await pedir("crear", { ...borrador, nombre: "Andromeda", cpus: Math.min(4, equipo.hilos), memoriaMB: Math.min(8192, equipo.memoriaMaximaMB - 1024), discoGB: 64 }, null);
    await p.waitForSelector(".lanzar");
  }, true);

  if (corta) {
    await paso("Encender una cápsula vacía", async () => {
      await p.click(".lanzar");
      await hasta("llegar a órbita", 60, async () => (await capsula()).estado === "orbita");
      await esperar(15_000);
      const c = await capsula();
      if (c.estado !== "orbita") throw new Error(c.aviso ?? c.estado);
      await foto("02-en-orbita");
      const resolucion = await p.evaluate(() => document.querySelector(".vidrio").dataset.resolucion);
      await pedir("abortar", id);
      await hasta("abortar", 20, enTierra);
      return `pantalla de ${resolucion}, ${c.emulada ? "emulada" : "con hipervisor"}`;
    });
    return;
  }

  await paso("Recorrer los temas", async () => {
    for (const tema of ["nebulosa", "codigo", "steampunk", "sakura", "kintsugi", "vaporwave", "sala"]) {
      await pedir("fijarAjustes", { tema });
      await esperar(1500);
      await foto(`02-tema-${tema}`);
    }
    // El fondo animado se dibuja sin tarjeta de video en estas computadoras: apagado, la cápsula va a su velocidad real.
    await pedir("fijarAjustes", { fondoAnimado: false });
  });

  let iso = "";
  await paso("Descargar Andromeda Linux", async () => {
    const desde = Date.now();
    await p.click('.prevuelo button:has-text("Descargar Andromeda Linux")', { timeout: 30_000 });
    await esperar(8000);
    await foto("03-descargando");
    iso = await hasta("la descarga", 2400, async () => {
      const e = await estado();
      if (e.linux.fase === "falla") throw new Error(e.linux.mensaje);
      return (await capsula()).config.rutaISO;
    }, 2000);
    const { size } = fs.statSync(iso);
    await foto("04-descargada");
    return `${path.basename(iso)}, ${(size / 1e9).toFixed(2)} GB en ${segundos(desde)} s`;
  }, true);

  await paso("Instalar Andromeda Linux", async () => {
    await p.click(".lanzar");
    await hasta("llegar a órbita", 60, async () => (await capsula()).estado === "orbita");
    const { direccionCarpetas } = await capsula();
    fs.writeFileSync(path.join(esclusa(), "ks.cfg"), respuestas(iso, direccionCarpetas));
    await esperar(9000);
    await enfocar();
    await foto("05-menu-de-la-iso");
    // La consola del menú: el instalador de la ISO, con las respuestas de la esclusa en vez de las preguntas.
    await p.keyboard.press("KeyC");
    await esperar(1500);
    await escribir(`linux /images/pxeboot/vmlinuz inst.stage2=hd:LABEL=${etiqueta(iso)} inst.ks=${direccionCarpetas}/Esclusa/ks.cfg\n`, 50);
    await esperar(2500);
    await escribir("initrd /images/pxeboot/initrd.img\n", 50);
    await esperar(4000);
    await foto("06-consola-del-menu");
    await escribir("boot\n", 50);
    const desde = Date.now();
    let siguiente = 20;
    await hasta("la instalación", 3600, async () => {
      if (segundos(desde) >= siguiente) {
        await foto(`07-instalando-${String(siguiente).padStart(4, "0")}`);
        siguiente += siguiente < 180 ? 40 : 180;
      }
      return enTierra();
    }, 1000);
    const { aviso, usoDisco } = await capsula();
    if (aviso) throw new Error(aviso);
    if (usoDisco < 3e9) throw new Error(`el disco quedó con ${usoDisco} bytes`);
    return `${Math.round(segundos(desde) / 60)} min, disco de ${(usoDisco / 1e9).toFixed(1)} GB`;
  }, true);

  await pedir("tomarInstantanea", id, "Recién instalada").catch((e) => decir(`instantánea: ${e.message}`));

  await paso("Encender Andromeda Linux desde su disco", async () => {
    fs.rmSync(path.join(esclusa(), "informe.txt"), { force: true });
    await p.click(".lanzar");
    const desde = Date.now();
    let siguiente = 15;
    const informe = await hasta("el escritorio", 1200, async () => {
      if (segundos(desde) >= siguiente) {
        await foto(`08-encendiendo-${String(siguiente).padStart(4, "0")}`);
        siguiente += siguiente < 120 ? 25 : 90;
      }
      if (await enTierra()) throw new Error(`la cápsula aterrizó sola: ${(await capsula()).aviso}`);
      const ruta = path.join(esclusa(), "informe.txt");
      return fs.existsSync(ruta) && fs.readFileSync(ruta, "utf8");
    }, 1000);
    fs.writeFileSync(path.join(salida, "informe-de-la-capsula.txt"), informe);
    await esperar(12_000);
    await foto("09-escritorio");
    if (!/Andromeda Capsule/.test(informe)) throw new Error("la computadora virtual no se llama Andromeda Capsule");
    return `${segundos(desde)} s hasta el escritorio`;
  }, true);

  await paso("La resolución sigue a la ventana", async () => {
    const [pedida, real] = await p.evaluate(() => {
      const v = document.querySelector(".vidrio");
      return [`${Math.floor(v.clientWidth / 8) * 8}x${Math.floor(v.clientHeight / 2) * 2}`, v.dataset.resolucion];
    });
    if (pedida !== real) throw new Error(`la ventana pide ${pedida} y la cápsula está en ${real}`);
    return real;
  });

  const { direccionCarpetas: direccion } = await capsula();
  await paso("Escribir en la cápsula", async () => {
    await enfocar();
    const v = await p.locator(".vidrio").boundingBox();
    await p.mouse.click(v.x + v.width / 2, v.y + v.height / 2);
    await esperar(800);
    await escribir(`echo Tecleado-$((6*7)) > /tmp/t.txt; curl -s -T /tmp/t.txt ${direccion}/Esclusa/\n`);
    const texto = await llega("t.txt", 30);
    if (texto.trim() !== "Tecleado-42") throw new Error(`llegó «${texto.trim()}»`);
    await foto("10-tecleado");
  });

  await paso("Copiar en la computadora y pegar en la cápsula", async () => {
    const agente = await p.evaluate(() => document.querySelector(".vidrio").dataset.agente);
    if (agente !== "true") throw new Error("el agente del portapapeles no contesta");
    await app.evaluate(({ clipboard }, texto) => clipboard.writeText(texto), `echo "Pegado: ñandú €" > /tmp/p.txt; curl -s -T /tmp/p.txt ${direccion}/Esclusa/`);
    await p.evaluate(() => document.activeElement?.blur());
    await enfocar();
    await esperar(1500);
    await p.keyboard.press("Control+Shift+KeyV");
    await esperar(1200);
    await foto("11-pegado");
    await escribir("\n");
    const texto = await llega("p.txt", 30);
    if (texto.trim() !== "Pegado: ñandú €") throw new Error(`llegó «${texto.trim()}»`);
  });

  await paso("Copiar en la cápsula y pegar en la computadora", async () => {
    await app.evaluate(({ clipboard }) => clipboard.writeText("antes"));
    await escribir("\nprintf Copiado-%s $((6*8)) | (wl-copy || xclip -selection clipboard)\n");
    const texto = await hasta("que llegue el texto", 20, async () => {
      const x = await app.evaluate(({ clipboard }) => clipboard.readText());
      return x !== "antes" && x;
    });
    if (texto !== "Copiado-48") throw new Error(`llegó «${texto}»`);
  });

  await paso("Medir la fluidez", async () => {
    await escribir("\ntimeout 12 yes 'Andromeda Capsule mide sus cuadros por segundo'\n");
    await esperar(2500);
    const medir = () => p.evaluate(() => new Promise((bien) => {
      const v = document.querySelector(".vidrio");
      delete v.dataset.medida;
      v.dispatchEvent(new Event("medir"));
      const reloj = setInterval(() => {
        if (v.dataset.medida) {
          clearInterval(reloj);
          bien({ ...JSON.parse(v.dataset.medida), cuando: performance.now() });
        }
      }, 5);
    }));
    const a = await medir();
    await esperar(5000);
    const b = await medir();
    await esperar(6000);
    const s = (b.cuando - a.cuando) / 1000;
    return `${((b.cuadros - a.cuadros) / s).toFixed(1)} cuadros por segundo, ${((b.bytes - a.bytes) / s / 1e6).toFixed(0)} MB/s, ${b.conGL ? "WebGL" : "lienzo 2D"}`;
  });

  const salidaDeSonido = process.env.PRUEBA_SONIDO;
  if (salidaDeSonido) {
    await paso("Oír la cápsula", async () => {
      const oido = [];
      const escucha = spawn("parec", ["-d", `${salidaDeSonido}.monitor`, "--format=s16le", "--rate=48000", "--channels=2"], { stdio: ["ignore", "pipe", "ignore"] });
      escucha.stdout.on("data", (x) => oido.push(x));
      await escribir("\npw-play $(find /usr/share/sounds -name 'alarm-clock-elapsed.oga' | head -1)\n");
      await esperar(9000);
      escucha.kill();
      const muestras = Buffer.concat(oido);
      let maximo = 0;
      for (let i = 0; i + 1 < muestras.length; i += 2) maximo = Math.max(maximo, Math.abs(muestras.readInt16LE(i)));
      if (maximo < 500) throw new Error(`silencio (${muestras.length} bytes, máximo ${maximo})`);
      return `volumen máximo ${Math.round((maximo / 32767) * 100)} %`;
    });
  }

  if (!enWindows) {
    await paso("Devolver RAM con el globo", async () => {
      const antes = await capsula();
      await pedir("valvula", id, false);
      await pedir("fijarGlobo", id, antes.minimoMB);
      await esperar(15_000);
      const despues = await capsula();
      await foto("12-globo");
      await pedir("valvula", id, true);
      return `de ${antes.objetivoMB} a ${despues.objetivoMB} MB; la cápsula usa ${despues.usadaMB} MB`;
    });

    await paso("Suspender y continuar", async () => {
      await enfocar();
      await escribir("\nMARCA=sigue-aqui\n");
      const desde = Date.now();
      await p.click('.mandos button:has-text("Suspender")');
      await hasta("suspender", 180, enTierra);
      const c = await capsula();
      if (!c.suspendida) throw new Error(`no quedó suspendida: ${c.aviso}`);
      const guardar = segundos(desde);
      await foto("13-suspendida");
      const otra = Date.now();
      await p.click(".lanzar");
      await hasta("continuar", 180, async () => (await capsula()).estado === "orbita");
      const cargar = segundos(otra);
      await esperar(5000);
      await enfocar();
      await escribir(`\necho $MARCA > /tmp/s.txt; curl -s -T /tmp/s.txt ${direccion}/Esclusa/\n`);
      const texto = await llega("s.txt", 40);
      if (texto.trim() !== "sigue-aqui") throw new Error(`llegó «${texto.trim()}»`);
      await foto("14-continuada");
      return `guardar ${guardar} s, continuar ${cargar} s`;
    });
  }

  await paso("Pantalla completa", async () => {
    await p.click('.mandos button:has-text("Pantalla completa")');
    await esperar(7000);
    await foto("15-pantalla-completa");
    const r = await p.evaluate(() => [document.querySelector(".vidrio").dataset.resolucion, innerWidth, innerHeight, devicePixelRatio].join(" "));
    await p.evaluate(() => document.exitFullscreen());
    await esperar(4000);
    return r;
  });

  await paso("Apagar", async () => {
    const desde = Date.now();
    await p.click('.mandos button:has-text("Apagar")');
    await esperar(4000);
    await foto("16-apagando");
    await hasta("el apagado", 120, enTierra);
    const { aviso } = await capsula();
    if (aviso) throw new Error(aviso);
    return `${segundos(desde)} s`;
  });
}

// MARK: Las respuestas del instalador

/** La etiqueta de volumen de la ISO, con que el instalador la busca. */
function etiqueta(iso) {
  const archivo = fs.openSync(iso, "r");
  const bytes = Buffer.alloc(32);
  fs.readSync(archivo, bytes, 0, 32, 16 * 2048 + 40);
  fs.closeSync(archivo);
  return bytes.toString("latin1").trim();
}

/** El kickstart que trae la ISO, más lo que una persona elegiría en pantalla y un informe al llegar al escritorio. */
function respuestas(iso, direccion) {
  const carpeta = fs.mkdtempSync(path.join(os.tmpdir(), "ks-"));
  execFileSync("7z", ["x", "-y", `-o${carpeta}`, iso, "ks.cfg"], { stdio: "ignore" });
  return `${fs.readFileSync(path.join(carpeta, "ks.cfg"), "utf8")}

lang es_MX.UTF-8
keyboard --xlayouts=us
timezone America/Mexico_City --utc
ignoredisk --only-use=vda
zerombr
clearpart --all --initlabel
autopart
rootpw --lock
user --name=piloto --gecos=Piloto --groups=wheel --password=piloto --plaintext
poweroff

%post
mkdir -p /etc/plasmalogin.conf.d /etc/sddm.conf.d /etc/xdg/autostart
printf '[Autologin]\\nUser=piloto\\nSession=plasma\\n' | tee /etc/plasmalogin.conf.d/zz-prueba.conf > /etc/sddm.conf.d/zz-prueba.conf
rm -f /etc/xdg/autostart/bazzite-announcement.desktop /home/piloto/.config/autostart/bazzite-portal.desktop /var/home/piloto/.config/autostart/bazzite-portal.desktop
cat > /etc/informe-capsula.sh <<'GUION'
#!/bin/bash
for _ in $(seq 1 60); do pgrep -x plasmashell > /dev/null && break; sleep 2; done
sleep 25
pkill -f org.andromeda.despegue; pkill -i -f 'yafti|plasma-welcome|steam'
{
  grep PRETTY_NAME /etc/os-release; uname -r; cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name
  echo "procesadores: $(nproc)"; free -m; systemd-analyze; systemd-detect-virt; echo "sesión: $XDG_SESSION_TYPE $XDG_CURRENT_DESKTOP"
  kscreen-doctor -o 2>&1 | sed 's/\\x1b\\[[0-9;]*m//g' | cut -c1-300; pgrep -a vdagent; pactl list short sinks
  lspci -k | grep -iE 'virtio|audio|vga' ; systemctl --failed --no-legend --plain
  command -v wl-copy xclip konsole ptyxis
} > /tmp/informe.txt 2>&1
(konsole || ptyxis --new-window) > /dev/null 2>&1 &
sleep 6
curl -s -T /tmp/informe.txt ${direccion}/Esclusa/
GUION
printf '[Desktop Entry]\\nType=Application\\nName=Informe\\nExec=/usr/bin/bash /etc/informe-capsula.sh\\n' > /etc/xdg/autostart/informe-capsula.desktop
exit 0
%end
`;
}

let error = null;
try {
  await todo();
} catch (e) {
  error = e;
  decir(`La prueba se detuvo: ${e.message}`);
} finally {
  await foto("99-final");
  if (id && !(await enTierra().catch(() => true))) await pedir("abortar", id).catch(() => {});
  for (const x of fs.existsSync(path.join(datos, "Registros")) ? fs.readdirSync(path.join(datos, "Registros")) : []) {
    fs.copyFileSync(path.join(datos, "Registros", x), path.join(salida, x));
  }
  fs.writeFileSync(path.join(salida, "resultado.json"), JSON.stringify(resultados, null, 2));
  await Promise.race([app.evaluate(({ app }) => app.exit(0)).catch(() => {}), esperar(5000)]);
}
const fallas = resultados.filter((x) => !x.bien);
decir(`${resultados.length - fallas.length} de ${resultados.length} pasos bien`);
process.exit(error || fallas.length > 0 ? 1 : 0);

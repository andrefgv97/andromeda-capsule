// La prueba grande: abre la app ya instalada y hace con ella lo que haría una persona. Recorre los temas, descarga
// Andromeda Linux, la instala en una cápsula (con respuestas automáticas que entrega la esclusa), la enciende y prueba
// el teclado, el portapapeles, los archivos, el globo de RAM, suspender y apagar. La corre GitHub en Windows y en Linux.
//
//   node pruebas/completa.mjs <programa> <carpeta para capturas y registro>
//
// Con PRUEBA_CORTA=1 solo abre la app, busca el hipervisor y enciende una cápsula vacía: sirve para revisar cada
// paquete. Con PRUEBA_SONIDO=<orden que escribe lo que suena, en s16le> también escucha si la cápsula suena.
import { execFileSync, spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { abrir, app, capsula, correr, crear, cual, datos, decir, despertador, enfocar, enTierra, esclusa, escribir, esperar, estado, foto, hasta, lanzar, llega, p, paso, pedir, salida, segundos } from "./comun.mjs";

const enWindows = process.platform === "win32";
const corta = process.env.PRUEBA_CORTA === "1";

await correr(async () => {
  await abrir();
  await paso("Crear una cápsula", () => crear("linux", { nombre: "Andromeda", discoGB: 64 }), true);
  const id = cual();

  if (corta) {
    await paso("Encender una cápsula vacía", async () => {
      await lanzar();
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
    await lanzar();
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
    const disco = path.join(datos, "Capsulas", `${id}.capsula`, "disco.qcow2");
    const destrabar = despertador(300, () => tamano(disco) > 1e6);
    let siguiente = 20;
    await hasta("la instalación", 3600, async () => {
      if (segundos(desde) >= siguiente) {
        await foto(`07-instalando-${String(siguiente).padStart(4, "0")}`);
        siguiente += siguiente < 180 ? 40 : 180;
      }
      await destrabar();
      return enTierra();
    }, 1000);
    const { aviso, usoDisco } = await capsula();
    if (aviso) throw new Error(aviso);
    if (usoDisco < 3e9) throw new Error(`el disco quedó con ${usoDisco} bytes`);
    return `${Math.round(segundos(desde) / 60)} min, disco de ${(usoDisco / 1e9).toFixed(1)} GB${destrabar.nota()}`;
  }, true);

  await pedir("tomarInstantanea", id, "Recién instalada").catch((e) => decir(`instantánea: ${e.message}`));

  await paso("Encender Andromeda Linux desde su disco", async () => {
    fs.rmSync(path.join(esclusa(), "informe.txt"), { force: true });
    await lanzar();
    const desde = Date.now();
    const destrabar = despertador(420, () => false);
    let siguiente = 15;
    const informe = await hasta("el escritorio", 1200, async () => {
      if (segundos(desde) >= siguiente) {
        await foto(`08-encendiendo-${String(siguiente).padStart(4, "0")}`);
        siguiente += siguiente < 120 ? 25 : 90;
      }
      if (await enTierra()) throw new Error(`la cápsula aterrizó sola: ${(await capsula()).aviso}`);
      await destrabar();
      const ruta = path.join(esclusa(), "informe.txt");
      return fs.existsSync(ruta) && fs.readFileSync(ruta, "utf8");
    }, 1000);
    fs.writeFileSync(path.join(salida, "informe-de-la-capsula.txt"), informe);
    await esperar(12_000);
    await foto("09-escritorio");
    if (!/Andromeda Capsule/.test(informe)) throw new Error("la computadora virtual no se llama Andromeda Capsule");
    return `${segundos(desde)} s hasta el escritorio${destrabar.nota()}`;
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

  await paso("Abrir la esclusa con el administrador de archivos de KDE (WebDAV)", async () => {
    await escribir(`kioclient ls ${direccion.replace("http", "webdav")}/Esclusa/ > /tmp/w.txt 2>&1; curl -s -T /tmp/w.txt ${direccion}/Esclusa/\n`);
    const texto = await llega("w.txt", 40);
    if (!/^ks\.cfg$/m.test(texto)) throw new Error(`contestó «${texto.trim().slice(0, 200)}»`);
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
    // KDE con Wayland no deja que el agente vea lo que se copia: se instala el ayudante que ofrece la app, como dice ahí.
    await p.click(".columna details summary");
    await p.click(".columna details .comando .boton");
    await enfocar();
    await esperar(1500);
    await p.keyboard.press("Control+Shift+KeyV");
    await esperar(1200);
    await escribir("\n");
    await esperar(5000);
    await foto("12-ayudante");
    await app.evaluate(({ clipboard }) => clipboard.writeText("antes"));
    await escribir("printf Copiado-%s $((6*8)) | wl-copy\n");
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

  if (process.env.PRUEBA_SONIDO) {
    await paso("Oír la cápsula", async () => {
      const oido = [];
      const [orden, ...lista] = process.env.PRUEBA_SONIDO.split(" ");
      const escucha = spawn(orden, lista, { stdio: ["ignore", "pipe", "inherit"] });
      escucha.stdout.on("data", (x) => oido.push(x));
      await esperar(3000);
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
      await foto("13-globo");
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
      await foto("14-suspendida");
      const otra = Date.now();
      await p.click(".lanzar");
      await hasta("continuar", 180, async () => (await capsula()).estado === "orbita");
      const cargar = segundos(otra);
      await esperar(5000);
      await enfocar();
      await escribir(`\necho $MARCA > /tmp/s.txt; curl -s -T /tmp/s.txt ${direccion}/Esclusa/\n`);
      const texto = await llega("s.txt", 40);
      if (texto.trim() !== "sigue-aqui") throw new Error(`llegó «${texto.trim()}»`);
      await foto("15-continuada");
      return `guardar ${guardar} s, continuar ${cargar} s`;
    });
  }

  await paso("Pantalla completa", async () => {
    await p.click('.mandos button:has-text("Pantalla completa")');
    await esperar(7000);
    await foto("16-pantalla-completa");
    const r = await p.evaluate(() => [document.querySelector(".vidrio").dataset.resolucion, innerWidth, innerHeight, devicePixelRatio].join(" "));
    await p.evaluate(() => document.exitFullscreen());
    await esperar(4000);
    return r;
  });

  await paso("Apagar", async () => {
    const desde = Date.now();
    let veces = 0;
    while (!(await enTierra())) {
      if (++veces > 3) throw new Error("el sistema no hizo caso tres veces");
      await p.click('.mandos button:has-text("Apagar")');
      await esperar(5000);
      await foto(`17-apagando${veces > 1 ? `-${veces}` : ""}`);
      // KDE pregunta si de verdad se apaga: Entrar es sí.
      if (!(await enTierra())) {
        await enfocar();
        await p.keyboard.press("Enter");
      }
      // Si el sistema no hace caso, al minuto la app lo dice y el botón sirve otra vez.
      await hasta("el apagado", 120, async () => ["tierra", "orbita"].includes((await capsula()).estado));
    }
    const { aviso } = await capsula();
    if (aviso) throw new Error(aviso);
    return `${segundos(desde)} s${veces > 1 ? `, a la ${veces}.ª vez` : ""}`;
  });

  // Con una tarjeta de video (o la de mentira que GitHub presta, vgem) se prueba también la aceleración 3D.
  if (fs.existsSync("/dev/dri/renderD128")) {
    await paso("Encender con aceleración 3D", async () => {
      fs.rmSync(path.join(esclusa(), "informe.txt"), { force: true });
      const { config } = await capsula();
      await pedir("actualizar", { ...config, aceleracion3D: true });
      await lanzar();
      await llega("informe.txt", 900);
      await esperar(9000);
      await enfocar();
      await escribir(`\n(glxinfo -B || eglinfo -B) > /tmp/g.txt 2>&1; curl -s -T /tmp/g.txt ${direccion}/Esclusa/\n`);
      const texto = await llega("g.txt", 60);
      fs.writeFileSync(path.join(salida, "informe-3d.txt"), texto);
      await foto("18-con-3d");
      const tarjeta = /renderer string:\s*(.+)/i.exec(texto)?.[1] ?? texto.slice(0, 200);
      if (!/virgl/i.test(texto)) throw new Error(`la cápsula dibuja con ${tarjeta}`);
      const { sinSuspender } = await capsula();
      if (!sinSuspender) throw new Error("la app debería avisar que no se puede suspender con 3D");
      return tarjeta;
    });
  }
});

/** Lo que mide un archivo que QEMU tiene abierto: en Windows, preguntar por el nombre puede dar un dato viejo. */
function tamano(ruta) {
  const archivo = fs.openSync(ruta, "r");
  const { size } = fs.fstatSync(archivo);
  fs.closeSync(archivo);
  return size;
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

// Temporal: con la app de verdad y Andromeda Linux instalada, repite «pantalla completa, salir, Apagar» y mira dentro de la cápsula si el aviso llega.
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { abrir, app, capsula, correr, crear, cual, decir, enfocar, enTierra, escribir, esclusa, esperar, foto, hasta, lanzar, llega, p, paso, pedir, salida, segundos } from "../../escritorio/pruebas/comun.mjs";

const iso = path.resolve(process.argv[4]), minutos = Number(process.argv[5]), serie = process.env.SERIE;
const leer = () => (fs.existsSync(serie) ? fs.readFileSync(serie, "utf8").replace(/\x1b\[[0-9;?]*[ -/]*[@-~]|\r/g, "") : "");
const vigia = () => Object.fromEntries([...(leer().split("\n").slice(0, -1).filter((l) => l.startsWith("V ")).at(-1) ?? "").matchAll(/(\w+)=([\d.]+)/g)].map((x) => [x[1], Number(x[2])]));
const ver = async (nombre) => console.log(`FOTO ${nombre} ${(await p.screenshot({ type: "jpeg", quality: 35 })).toString("base64")}`);
const VIGIA = fs.readFileSync(new URL("./vigia-dentro.py", import.meta.url), "utf8");
await correr(async () => {
  await abrir();
  await pedir("fijarAjustes", { fondoAnimado: false });
  await paso("Crear", () => crear("linux", { nombre: "Ensayo", discoGB: 64, rutaISO: iso }), true);
  const id = cual();
  await paso("Instalar", async () => {
    await lanzar();
    const { direccionCarpetas: d } = await capsula();
    fs.writeFileSync(path.join(esclusa(), "ks.cfg"), respuestas(d));
    await esperar(9000); await enfocar(); await p.keyboard.press("KeyC"); await esperar(1500);
    await escribir(`linux /images/pxeboot/vmlinuz inst.stage2=hd:LABEL=Andromeda-45-x86_64 inst.ks=${d}/Esclusa/ks.cfg\n`, 50); await esperar(2500);
    await escribir("initrd /images/pxeboot/initrd.img\n", 50); await esperar(4000); await escribir("boot\n", 50);
    const desde = Date.now(); await hasta("la instalación", 3600, enTierra, 2000);
    if ((await capsula()).usoDisco < 3e9) throw new Error("no se instaló");
    return `${Math.round(segundos(desde) / 60)} min`;
  }, true);
  await paso("Encender", async () => { await lanzar(); await llega("informe.txt", 1200); await esperar(12_000); return JSON.stringify(vigia()); }, true);
  const fin = Date.now() + minutos * 60_000;
  let vueltas = 0, mudas = 0;
  while (Date.now() < fin && !(await enTierra())) {
    vueltas++;
    await p.click('.mandos button:has-text("Pantalla completa")'); await esperar(7000); await p.evaluate(() => document.exitFullscreen()); await esperar(4000);
    const antes = vigia(), largo = leer().length;
    await p.click('.mandos button:has-text("Apagar")');
    const bien = await hasta("el diálogo", 9, () => vigia().dialogo > 0, 200).catch(() => false);
    await esperar(1500);
    if (!bien) {
      mudas++;
      await ver(`muda-${vueltas}`); await enfocar(); const m = leer().length; await p.keyboard.press("Enter"); await esperar(3000);
      decir(`######## vuelta ${vueltas}: SIN DIÁLOGO · antes ${JSON.stringify(antes)} · ahora ${JSON.stringify(vigia())} · tras Enter llegó: ${leer().slice(m).split("\n").filter((l) => l.startsWith("E ")).join(" | ")}\n${leer().slice(largo).split("\n").filter((l) => /^[JED] /.test(l)).join("\n").slice(0, 4000)}`);
      await esperar(20_000); await ver(`muda-${vueltas}-después`);
    } else { await enfocar(); for (let i = 0; i < 4 && vigia().dialogo > 0; i++) { await p.keyboard.press("Escape"); await esperar(1500); } }
    await hasta("volver a órbita", 30, async () => (await capsula()).estado === "orbita").catch((e) => decir(e.message));
    await esperar(800);
  }
  decir(`######## TOTAL: ${vueltas} vueltas, ${mudas} sin diálogo · ${JSON.stringify(vigia())}`);
});

function respuestas(d) {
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
cat > /etc/vigia.py <<'GUION'
${VIGIA}
GUION
printf '[Unit]\\nDescription=Vigia\\n[Service]\\nExecStart=/usr/bin/python3 /etc/vigia.py\\nRestart=always\\n[Install]\\nWantedBy=multi-user.target\\n' > /etc/systemd/system/vigia.service
mkdir -p /etc/systemd/system/multi-user.target.wants; ln -s /etc/systemd/system/vigia.service /etc/systemd/system/multi-user.target.wants/vigia.service
cat > /etc/informe-capsula.sh <<'GUION'
#!/bin/bash
for _ in $(seq 1 60); do pgrep -x plasmashell > /dev/null && break; sleep 2; done
sleep 25
pkill -f org.andromeda.despegue; pkill -i -f 'yafti|plasma-welcome|steam'
(konsole || ptyxis --new-window) > /dev/null 2>&1 &
sleep 6
echo listo | curl -s -T - ${d}/Esclusa/informe.txt
GUION
printf '[Desktop Entry]\\nType=Application\\nName=Informe\\nExec=/usr/bin/bash /etc/informe-capsula.sh\\n' > /etc/xdg/autostart/informe-capsula.desktop
exit 0
%end
`;
}

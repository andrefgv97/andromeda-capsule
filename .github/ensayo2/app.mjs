// Temporal: enciende el instalador varias veces con la app de verdad y, si se atora, le pregunta al núcleo en qué.
import fs from "node:fs";
import path from "node:path";
import { abrir, app, capsula, correr, crear, cual, decir, enfocar, enTierra, escribir, esclusa, esperar, foto, hasta, lanzar, p, paso, pedir, salida, segundos } from "../../escritorio/pruebas/comun.mjs";

const iso = path.resolve(process.argv[4]), variante = process.argv[5], serie = process.env.SERIE;
const leer = () => (fs.existsSync(serie) ? fs.readFileSync(serie, "utf8").replace(/\x1b\[[0-9;?]*[ -/]*[@-~]|\r/g, "") : "");
const mandar = async (nombre) => {
  const imagen = await p.locator(".vidrio").screenshot({ type: "jpeg", quality: 40 });
  console.log(`FOTO ${nombre} ${imagen.toString("base64")}`);
};
await correr(async () => {
  await abrir();
  await pedir("fijarAjustes", { fondoAnimado: false });
  await paso("Crear", () => crear("linux", { nombre: "Ensayo", discoGB: 64, rutaISO: iso, audio: variante !== "mudo" }), true);
  const id = cual();
  for (let vuelta = 1; vuelta <= 6; vuelta++) {
    await paso(`${variante}, vuelta ${vuelta}`, async () => {
      fs.rmSync(path.join(esclusa(), "pre.txt"), { force: true });
      await lanzar();
      const { direccionCarpetas: d } = await capsula();
      fs.writeFileSync(path.join(esclusa(), "ks.cfg"), `text\nostreecontainer --url=/run/install/repo/container --transport=oci --no-signature-verification\n%pre\ncurl -s -T /proc/cmdline ${d}/Esclusa/pre.txt\n%end\n`);
      await esperar(9000);
      await enfocar();
      await p.keyboard.press("KeyC");
      await esperar(1500);
      await escribir(`linux /images/pxeboot/vmlinuz inst.stage2=hd:LABEL=Andromeda-45-x86_64 inst.ks=${d}/Esclusa/ks.cfg sysrq_always_enabled=1 printk.time=1 console=ttyS0 console=tty0\n`, 50);
      await esperar(2500);
      await escribir("initrd /images/pxeboot/initrd.img\n", 50);
      await esperar(4000);
      await escribir("boot\n", 50);
      const desde = Date.now();
      let largo = 0, cambio = Date.now();
      try {
        await hasta("que empiece el instalador", 400, () => {
          const x = leer().length;
          if (x !== largo) { largo = x; cambio = Date.now(); }
          if (segundos(cambio) > 100) throw new Error("se atoró");
          return fs.existsSync(path.join(esclusa(), "pre.txt"));
        }, 1000);
        const huecos = [];
        let antes = 0, linea = "";
        for (const l of leer().split("\n")) {
          const t = Number(/^\[\s*(\d+\.\d+)\]/.exec(l)?.[1] ?? NaN);
          if (Number.isNaN(t)) continue;
          if (t - antes > 5) huecos.push(`${(t - antes).toFixed(0)} s entre «${linea.slice(0, 110)}» y «${l.slice(0, 110)}»`);
          antes = t; linea = l;
        }
        return `llega en ${segundos(desde)} s${segundos(desde) > 90 ? `; huecos: ${huecos.join(" | ")}` : ""}`;
      } catch (error) {
        const texto = leer();
        decir(`se atoró a los ${segundos(desde)} s; últimas líneas:\n${texto.split("\n").slice(-12).join("\n")}`);
        await mandar("atorada");
        await enfocar();
        for (const letra of ["KeyW", "KeyL", "KeyT", "KeyQ"]) {
          await p.keyboard.down("AltLeft"); await p.keyboard.down("PrintScreen"); await p.keyboard.press(letra, { delay: 60 });
          await p.keyboard.up("PrintScreen"); await p.keyboard.up("AltLeft");
          await esperar(letra === "KeyT" ? 30_000 : 5000);
        }
        const nuevo = leer().slice(texto.length);
        console.log(`--- W y L (${nuevo.length} letras)\n${nuevo.split(/Show State\n/)[0].slice(0, 9000)}`);
        console.log(`--- PID 1\n${/task:systemd\s.*?(?=\n[^\n]*task:)/s.exec(nuevo)?.[0].slice(0, 3000) ?? "no salió"}`);
        console.log(`--- relojes\n${nuevo.split(/clockevents/i).slice(1).join("clockevents").slice(0, 6000)}`);
        await mandar("después");
        throw error;
      } finally {
        await pedir("abortar", id);
        await hasta("abortar", 20, enTierra);
      }
    });
  }
});

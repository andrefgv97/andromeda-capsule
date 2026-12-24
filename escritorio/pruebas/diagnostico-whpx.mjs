import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const motor = path.resolve(process.argv[2]);
const temporal = fs.mkdtempSync(path.join(os.tmpdir(), "whpx-"));
console.log(os.cpus()[0].model, os.cpus().length, "hilos,", os.release());

function medir(nombre, extra, { pausada = true, consola = false, maximo = 60 } = {}) {
  return new Promise((bien) => {
    const inicio = Date.now(), marcas = [], serie = path.join(temporal, `${nombre.replace(/\W+/g, "-")}.log`);
    const marcar = (que) => marcas.push(`${que} ${((Date.now() - inicio) / 1000).toFixed(1)} s`);
    const lista = ["-L", `${motor}/datos`, "-nodefaults", "-no-user-config", "-display", "none", ...(pausada ? ["-S"] : []), ...extra,
      "-chardev", "stdio,id=control,signal=off", "-object", "monitor-qmp,id=mando,chardev=control"];
    if (consola) {
      const variables = path.join(temporal, `${nombre.replace(/\W+/g, "-")}.fd`);
      fs.copyFileSync(`${motor}/firmware/ovmf-variables.fd`, variables);
      lista.push("-serial", `file:${serie}`, "-drive", `if=pflash,format=raw,unit=0,readonly=on,file=${motor}/firmware/ovmf-codigo.fd`, "-drive", `if=pflash,format=raw,unit=1,file=${variables}`);
    }
    const qemu = spawn(`${motor}/qemu-system-x86_64.exe`, lista, { stdio: ["pipe", "pipe", "pipe"] });
    let error = "", salida = "", pidio = false, llego = false;
    const salir = () => { if (!pidio) { pidio = true; marcar("pide salir"); qemu.stdin.write('{"execute":"quit"}\n'); } };
    qemu.stderr.on("data", (x) => (error += x));
    qemu.stdout.on("data", (x) => {
      const antes = salida;
      salida += x;
      if (!antes.includes('"QMP"') && salida.includes('"QMP"')) { marcar("saluda"); qemu.stdin.write('{"execute":"qmp_capabilities"}\n'); }
      if (!antes.includes('"return"') && salida.includes('"return"')) { marcar("contesta"); if (!consola) salir(); }
      if (!antes.includes("SHUTDOWN") && salida.includes("SHUTDOWN")) marcar("avisa que cierra");
    });
    const reloj = setInterval(() => {
      if (consola && !llego && fs.existsSync(serie) && fs.readFileSync(serie, "latin1").includes("Shell>")) { llego = true; marcar("llega a la consola"); salir(); }
      if (Date.now() - inicio > maximo * 1000) { marcar("SE ACABÓ EL TIEMPO"); qemu.kill("SIGKILL"); }
    }, 100);
    qemu.on("close", (codigo) => {
      clearInterval(reloj);
      marcar(`cierra con ${codigo}`);
      console.log(`${nombre}: ${marcas.join(" · ")}\n    ${error.trim().replaceAll(motor, "").split("\n").join("\n    ")}`);
      bien();
    });
  });
}

const q35 = ["-machine", "q35", "-m", "64"];
await medir("calentar con el emulador", [...q35, "-accel", "tcg", "-cpu", "max"]);
await medir("como la app", [...q35, "-accel", "whpx", "-cpu", "host"]);
await medir("como la app, otra vez", [...q35, "-accel", "whpx", "-cpu", "host"]);
await medir("sin pausa", [...q35, "-accel", "whpx", "-cpu", "host"], { pausada: false });
await medir("cpu qemu64", [...q35, "-accel", "whpx", "-cpu", "qemu64"]);
await medir("sin irqchip", [...q35, "-accel", "whpx,kernel-irqchip=off", "-cpu", "host"]);
await medir("consola", ["-machine", "q35,smm=off", "-m", "2048", "-smp", "4", "-accel", "whpx", "-cpu", "host", "-device", "virtio-vga"], { pausada: false, consola: true, maximo: 120 });
await medir("consola sin irqchip", ["-machine", "q35,smm=off", "-m", "2048", "-smp", "4", "-accel", "whpx,kernel-irqchip=off", "-cpu", "host", "-device", "virtio-vga"], { pausada: false, consola: true, maximo: 120 });

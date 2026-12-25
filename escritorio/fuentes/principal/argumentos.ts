import path from "node:path";
import type { ConfigCapsula } from "../comun/tipos.ts";
import type { RutasMotor } from "./motor.ts";

/** Lo que cambia de una computadora a otra o de un lanzamiento a otro. */
export interface Entorno {
  windows: boolean;
  acelerador: "kvm" | "whpx" | "tcg";
  motor: Pick<RutasMotor, "datos" | "firmware">;
  /** La carpeta de la cápsula. */
  carpeta: string;
  /** La ISO que está puesta en el lector. */
  iso: string | null;
  /** Dónde escucha la pantalla: «unix:<ruta>» en Linux, «127.0.0.1:0,to=…» en Windows. */
  pantalla: string;
  sonido: "pa" | "alsa" | "dsound" | null;
  socketTPM: string | null;
  /** El disco de controladores virtio-win, para Windows. */
  controladores: string | null;
  /** Aceleración 3D: la ruta de la tarjeta (/dev/dri/renderD128), o null sin ella. */
  tarjeta3D: string | null;
  /** Cargar la memoria guardada al suspender. */
  continuar: boolean;
}

/**
 * El modelo de computadora va fijo: cada cápsula ve siempre el mismo equipo, y su memoria guardada se puede cargar
 * aunque la app traiga un QEMU más nuevo (QEMU conserva los modelos anteriores).
 */
const MAQUINA = "pc-q35-11.2";

/** En las opciones de QEMU, una coma dentro de un valor se escribe doble. */
const valor = (texto: string) => texto.replaceAll(",", ",,");

/** Las órdenes con que QEMU arma la computadora de una cápsula. */
export function argumentos(c: ConfigCapsula, e: Entorno): string[] {
  const paraWindows = c.sistema === "windows";
  const lista: string[] = [
    "-name", valor(c.nombre || "Andromeda Capsule"),
    "-uuid", c.id.toLowerCase(),
    "-L", e.motor.datos,
    "-nodefaults",
    "-no-user-config",
    "-machine", `${MAQUINA},smm=off,hpet=off,vmport=off`,
    "-accel", e.acelerador === "tcg" ? "tcg,thread=multi" : e.acelerador,
    "-cpu", procesador(e.acelerador, paraWindows),
    "-smp", `cpus=${c.cpus},sockets=1,cores=${c.cpus},threads=1`,
    "-m", `${c.memoriaMB}M`,
    "-rtc", paraWindows ? "base=localtime,driftfix=slew" : "base=utc",
    // El sistema de la cápsula ve una computadora de la marca Andromeda.
    "-smbios", `type=1,manufacturer=Andromeda Phantom,product=Andromeda Capsule,uuid=${c.id.toLowerCase()}`,
    "-global", "ICH9-LPC.disable_s3=1",
    "-global", "ICH9-LPC.disable_s4=1",
    // La app le habla a QEMU por su entrada y su salida: ningún otro programa puede hacerlo.
    "-chardev", "stdio,id=control,signal=off",
    "-object", "monitor-qmp,id=mando,chardev=control",
    "-msg", "timestamp=on",

    "-drive", `if=pflash,format=raw,unit=0,readonly=on,file=${valor(e.motor.firmware[c.sistema].codigo)}`,
    "-drive", `if=pflash,format=raw,unit=1,file=${valor(path.join(e.carpeta, "efi-vars.fd"))}`,
    "-drive", `if=none,id=disco,format=qcow2,discard=unmap,detect-zeroes=unmap,file=${valor(path.join(e.carpeta, "disco.qcow2"))}`,
  ];
  if (!e.windows) {
    lista.push("-run-with", "exit-with-parent=on");
    lista.push("-sandbox", "on,obsolete=deny,elevateprivileges=deny,spawn=deny,resourcecontrol=deny");
  }

  // Arranca del disco; si todavía está vacío, el firmware sigue con la ISO. `isoPrimero` lo invierte.
  const ordenDisco = c.isoPrimero ? 2 : 1;
  const ordenISO = c.isoPrimero ? 1 : 2;
  if (paraWindows) {
    // SATA: Windows lo reconoce sin controladores y QEMU puede guardar su estado al suspender.
    lista.push("-device", `ide-hd,drive=disco,bus=ide.2,serial=andromeda,rotation_rate=1,bootindex=${ordenDisco}`);
  } else {
    lista.push("-device", `virtio-blk-pci,drive=disco,serial=andromeda,bootindex=${ordenDisco}`);
  }
  // El lector siempre está, aunque vacío: así se puede poner o quitar una ISO con la cápsula en órbita.
  if (e.iso) lista.push("-drive", `if=none,id=iso,format=raw,media=cdrom,readonly=on,file=${valor(e.iso)}`);
  lista.push("-device", `ide-cd,id=lector,${e.iso ? "drive=iso," : ""}bus=ide.0,bootindex=${ordenISO}`);
  if (paraWindows && e.controladores) {
    lista.push("-drive", `if=none,id=controladores,format=raw,media=cdrom,readonly=on,file=${valor(e.controladores)}`);
    lista.push("-device", "ide-cd,drive=controladores,bus=ide.1");
  }

  lista.push("-netdev", "user,id=red");
  lista.push("-device", `${paraWindows ? "e1000e" : "virtio-net-pci"},netdev=red,mac=${c.direccionMAC},romfile=`);
  lista.push("-device", "qemu-xhci,id=usb", "-device", "usb-tablet,bus=usb.0");
  // En cuanto Linux carga su controlador, este teclado releva al PS/2 de siempre: si la cápsula se queda quieta un
  // momento, recuerda el doble de teclas.
  if (!paraWindows) lista.push("-device", "virtio-keyboard-pci");
  lista.push("-object", "rng-builtin,id=azar", "-device", "virtio-rng-pci,rng=azar");
  // El globo le devuelve RAM a la computadora. QEMU no puede hacerlo en Windows: ahí solo cuenta la que se usa.
  lista.push("-device", e.windows ? "virtio-balloon-pci,id=globo" : "virtio-balloon-pci,id=globo,free-page-reporting=on,deflate-on-oom=on");

  const pantalla = `xres=${c.anchoPantalla},yres=${c.altoPantalla},max_outputs=1`;
  if (e.tarjeta3D) {
    lista.push("-device", `virtio-vga-gl,${pantalla}`);
    lista.push("-display", `egl-headless,rendernode=${valor(e.tarjeta3D)}`);
  } else {
    lista.push("-device", `virtio-vga,${pantalla}`);
  }
  lista.push("-vnc", `${e.pantalla},non-adaptive=on,lock-key-sync=off,key-delay-ms=0`);

  if (c.audio && e.sonido) {
    lista.push("-audiodev", `${e.sonido},id=sonido`);
    lista.push("-device", "ich9-intel-hda", "-device", `${c.microfono ? "hda-duplex" : "hda-output"},audiodev=sonido`);
  }
  if (c.portapapeles) {
    lista.push("-device", "virtio-serial-pci,id=serie");
    lista.push("-chardev", "qemu-vdagent,id=agente,name=vdagent,clipboard=on,mouse=off");
    lista.push("-device", "virtserialport,bus=serie.0,chardev=agente,name=com.redhat.spice.0");
  }
  if (e.socketTPM) {
    lista.push("-chardev", `socket,id=chrtpm,path=${valor(e.socketTPM)}`);
    lista.push("-tpmdev", "emulator,id=tpm0,chardev=chrtpm", "-device", "tpm-tis,tpmdev=tpm0");
  }
  if (e.continuar) lista.push("-incoming", "defer");
  return lista;
}

function procesador(acelerador: Entorno["acelerador"], paraWindows: boolean): string {
  if (acelerador === "tcg") return "max";
  // Las matrices de los Xeon nuevos (AMX): en algunos, el núcleo de Linux no arranca si QEMU se las ofrece con el
  // hipervisor de Windows.
  if (acelerador === "whpx") return "host,-amx-tile,-amx-int8,-amx-bf16,-amx-fp16,-amx-complex,-xfd";
  if (acelerador === "kvm" && paraWindows) {
    // Con estas ayudas de Hyper-V, Windows gasta mucho menos procesador cuando no hace nada.
    return "host,hv_relaxed,hv_vapic,hv_spinlocks=0x1fff,hv_vpindex,hv_synic,hv_time,hv_stimer,hv_frequencies";
  }
  return "host";
}

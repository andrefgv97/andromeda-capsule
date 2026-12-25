import assert from "node:assert/strict";
import path from "node:path";
import { test } from "node:test";
import type { ConfigCapsula } from "../fuentes/comun/tipos.ts";
import { argumentos, type Entorno } from "../fuentes/principal/argumentos.ts";

const config: ConfigCapsula = {
  id: "6F0E5B1C-0000-4000-8000-000000000001", nombre: "Pruebas, con coma", sistema: "linux", cpus: 4, memoriaMB: 4096, discoGB: 64, rutaISO: null,
  isoPrimero: false, rutaControladores: null, rutaCompartida: null, compartidaSoloLectura: false, anchoPantalla: 1920, altoPantalla: 1080,
  pantallaAdaptable: true, audio: true, microfono: false, portapapeles: true, esclusa: true, atajosDelSistema: true, aceleracion3D: false,
  direccionMAC: "52:54:00:aa:bb:cc", creada: "2026-12-24T00:00:00Z",
};
const firmware = { linux: { codigo: "/m/linux.fd", variables: "" }, windows: { codigo: "/m/windows.fd", variables: "" } };
const entorno: Entorno = {
  windows: false, acelerador: "kvm", motor: { datos: "/m/datos", firmware }, carpeta: "/c, rara", iso: null, pantalla: "unix:/s",
  sonido: "pa", socketTPM: null, controladores: null, tarjeta3D: null, continuar: false,
};
const tras = (lista: string[], clave: string) => lista.flatMap((x, i) => (lista[i - 1] === clave ? [x] : []));

test("las comas de los nombres y las rutas van dobles", () => {
  const lista = argumentos(config, entorno);
  assert.deepEqual(tras(lista, "-name"), ["Pruebas,, con coma"]);
  assert.ok(tras(lista, "-drive").some((x) => x.endsWith(`file=${path.join("/c,, rara", "disco.qcow2")}`)));
});

test("arranca del disco y deja la ISO para cuando esté vacío, salvo que se pida al revés", () => {
  const orden = (c: ConfigCapsula) => {
    const d = tras(argumentos(c, { ...entorno, iso: "/x.iso" }), "-device");
    return [d.find((x) => x.includes("drive=disco")), d.find((x) => x.includes("id=lector"))].map((x) => x?.match(/bootindex=(\d)/)?.[1]);
  };
  assert.deepEqual(orden(config), ["1", "2"]);
  assert.deepEqual(orden({ ...config, isoPrimero: true }), ["2", "1"]);
});

test("el lector de discos siempre está, aunque vacío", () => {
  assert.ok(tras(argumentos(config, entorno), "-device").some((x) => x.startsWith("ide-cd,id=lector,bus=")));
});

test("en Windows no se usa lo que ahí no existe", () => {
  const lista = argumentos(config, { ...entorno, windows: true, acelerador: "whpx", sonido: "dsound" });
  assert.ok(!lista.includes("-sandbox") && !lista.includes("-run-with"));
  assert.ok(!lista.join(" ").includes("free-page-reporting"));
  assert.deepEqual(tras(lista, "-accel"), ["whpx"]);
  assert.match(tras(lista, "-cpu")[0]!, /^host,.*-amx-tile/);
});

test("una cápsula de Windows lleva piezas que Windows reconoce solo", () => {
  const todo = argumentos({ ...config, sistema: "windows" }, { ...entorno, socketTPM: "/t" }).join(" ");
  for (const pieza of ["ide-hd,drive=disco", "e1000e", "tpm-tis", "hv_time", "file=/m/windows.fd"]) assert.ok(todo.includes(pieza), pieza);
  assert.ok(!todo.includes("virtio-blk"));
});

test("al continuar una misión espera la memoria guardada", () => {
  assert.deepEqual(tras(argumentos(config, { ...entorno, continuar: true }), "-incoming"), ["defer"]);
});

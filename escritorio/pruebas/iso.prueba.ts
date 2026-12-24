import assert from "node:assert/strict";
import { createHash, randomBytes } from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import type { ManifiestoLinux } from "../fuentes/comun/tipos.ts";
import { revisarManifiesto } from "../fuentes/principal/andromeda-linux.ts";
import { ArmadorISO } from "../fuentes/principal/iso-trabajador.ts";

const huella = (b: Uint8Array) => createHash("sha256").update(b).digest("hex");
const partes = [randomBytes(5 << 20), randomBytes(5 << 20), randomBytes(1234)];
const iso = Buffer.concat(partes);
const manifiesto: ManifiestoLinux = {
  nombre: "Andromeda Linux", version: "9.9", arquitectura: "x86_64", archivo: "andromeda-linux-9.9-x86_64.iso", tamano: iso.length, sha256: huella(iso),
  partes: partes.map((p, i) => ({ archivo: `andromeda-linux-9.9-x86_64.iso.part0${i + 1}`, tamano: p.length, sha256: huella(p) })),
};
const ruta = () => path.join(fs.mkdtempSync(path.join(os.tmpdir(), "iso-")), "x.parcial");

function bajar(a: ArmadorISO, hasta = iso.length, trozo = 700_001): void {
  while (a.hecho < hasta) assert.ok(a.agregar(iso.subarray(a.hecho, Math.min(hasta, a.hecho + trozo, a.hecho + manifiesto.partes[a.parte]!.tamano - a.enParte))));
}

test("arma la ISO y revisa cada parte y el total", () => {
  const r = ruta();
  const a = new ArmadorISO(r, manifiesto);
  a.abrir(() => {});
  bajar(a);
  assert.ok(a.completa && a.terminar());
  assert.equal(huella(fs.readFileSync(r)), manifiesto.sha256);
});

test("si se corta a mitad de una parte, sigue desde el último byte", () => {
  const r = ruta();
  const a = new ArmadorISO(r, manifiesto);
  a.abrir(() => {});
  bajar(a, 7_000_000);
  a.cerrar();
  const b = new ArmadorISO(r, manifiesto);
  b.abrir(() => {});
  assert.deepEqual([b.parte, b.enParte, b.hecho], [1, 7_000_000 - (5 << 20), 7_000_000]);
  bajar(b);
  assert.ok(b.terminar());
});

test("una parte dañada en el disco se descarta con todo lo que sigue", () => {
  const r = ruta();
  const mala = Buffer.from(iso);
  mala[(5 << 20) + 10]! ^= 0xff;
  fs.writeFileSync(r, mala);
  const a = new ArmadorISO(r, manifiesto);
  a.abrir(() => {});
  assert.deepEqual([a.parte, a.hecho], [1, 5 << 20]);
  assert.equal(fs.statSync(r).size, 5 << 20);
  bajar(a);
  assert.ok(a.terminar());
});

test("una parte que llega dañada de la red no se queda", () => {
  const a = new ArmadorISO(ruta(), manifiesto);
  a.abrir(() => {});
  bajar(a, 5 << 20);
  assert.equal(a.agregar(randomBytes(5 << 20)), false);
  assert.deepEqual([a.parte, a.enParte, a.hecho], [1, 0, 5 << 20]);
  bajar(a);
  assert.ok(a.terminar());
});

test("rechaza manifiestos incompletos o con nombres que se salen de la carpeta", () => {
  assert.ok(revisarManifiesto(structuredClone(manifiesto)));
  assert.equal(revisarManifiesto({ ...manifiesto, tamano: manifiesto.tamano + 1 }), null);
  assert.equal(revisarManifiesto({ ...manifiesto, archivo: "../andromeda-linux-9.9-x86_64.iso" }), null);
  assert.equal(revisarManifiesto({ ...manifiesto, partes: [{ ...manifiesto.partes[0]!, archivo: "../x" }, ...manifiesto.partes.slice(1)] }), null);
  assert.equal(revisarManifiesto({ ...manifiesto, arquitectura: "aarch64" }), null);
  assert.equal(revisarManifiesto(null), null);
});

import assert from "node:assert/strict";
import fs from "node:fs";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import { after, before, test } from "node:test";
import { type RaizCompartida, segmentos, ServidorCarpetas } from "../fuentes/principal/servidor.ts";

const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), "carpetas-")));
const raices: RaizCompartida[] = [
  { nombre: "Esclusa", carpeta: path.join(base, "esclusa"), soloLectura: false },
  { nombre: "Fotos", carpeta: path.join(base, "fotos"), soloLectura: true },
];
let permitido: number | null = process.pid;
let copiado = "";
const servidor = new ServidorCarpetas({ capsula: () => "Pruebas", raices: () => raices, pid: () => permitido, alCambiar: () => {}, alCopiar: (x) => void (copiado = x) });

/** Un pedido como los que hace la cápsula: con el nombre de la computadora vista desde dentro. */
function pedir(metodo: string, ruta: string, cuerpo?: string | Buffer, cabeceras: Record<string, string> = {}): Promise<{ codigo: number; texto: string; cabeceras: http.IncomingHttpHeaders }> {
  return new Promise((bien, mal) => {
    const p = http.request({ host: "127.0.0.1", port: servidor.puerto, method: metodo, path: ruta, agent: false, headers: { Host: `10.0.2.2:${servidor.puerto}`, ...cabeceras } }, (r) => {
      const trozos: Buffer[] = [];
      r.on("data", (x: Buffer) => trozos.push(x)).on("end", () => bien({ codigo: r.statusCode!, texto: Buffer.concat(trozos).toString(), cabeceras: r.headers }));
    });
    p.on("error", mal);
    p.end(cuerpo);
  });
}

before(async () => {
  for (const r of raices) fs.mkdirSync(r.carpeta);
  fs.writeFileSync(path.join(base, "secreto.txt"), "no");
  fs.writeFileSync(path.join(base, "fotos", "perro ñ.txt"), "guau");
  if (process.platform !== "win32") fs.symlinkSync(base, path.join(base, "esclusa", "escape"));
  await servidor.abrir(23_456);
});
after(() => {
  servidor.cerrar();
  fs.rmSync(base, { recursive: true, force: true });
});

test("sube, lista, baja por tramos, mueve y borra", async () => {
  assert.equal((await pedir("PUT", "/Esclusa/hola%20mundo.txt", "0123456789")).codigo, 201);
  assert.equal((await pedir("PUT", "/Esclusa/hola%20mundo.txt", "abcdefghij")).codigo, 204);
  assert.match((await pedir("GET", "/Esclusa/")).texto, /hola mundo\.txt/);
  const tramo = await pedir("GET", "/Esclusa/hola%20mundo.txt", undefined, { Range: "bytes=2-4" });
  assert.deepEqual([tramo.codigo, tramo.texto, tramo.cabeceras["content-range"]], [206, "cde", "bytes 2-4/10"]);
  assert.equal((await pedir("MKCOL", "/Esclusa/cosas")).codigo, 201);
  assert.equal((await pedir("MOVE", "/Esclusa/hola%20mundo.txt", undefined, { Destination: `http://10.0.2.2:${servidor.puerto}/Esclusa/cosas/hola.txt` })).codigo, 201);
  assert.equal(fs.readFileSync(path.join(base, "esclusa", "cosas", "hola.txt"), "utf8"), "abcdefghij");
  assert.equal((await pedir("DELETE", "/Esclusa/cosas")).codigo, 204);
  assert.equal(fs.existsSync(path.join(base, "esclusa", "cosas")), false);
});

test("habla WebDAV: la raíz muestra las dos carpetas y sus propiedades", async () => {
  const raiz = await pedir("PROPFIND", "/", undefined, { Depth: "1" });
  assert.equal(raiz.codigo, 207);
  assert.match(raiz.texto, /<D:href>\/Esclusa\/<\/D:href>/);
  assert.match(raiz.texto, /<D:href>\/Fotos\/<\/D:href>/);
  const fotos = await pedir("PROPFIND", "/Fotos/", undefined, { Depth: "1" });
  assert.match(fotos.texto, /perro%20%C3%B1\.txt/);
  assert.match(fotos.texto, /<D:getcontentlength>4<\/D:getcontentlength>/);
  assert.match((await pedir("OPTIONS", "/")).cabeceras.dav as string, /1, 2/);
});

test("la carpeta de solo lectura no se deja cambiar", async () => {
  assert.equal((await pedir("GET", "/Fotos/perro%20%C3%B1.txt")).texto, "guau");
  for (const [metodo, ruta] of [["PUT", "/Fotos/x"], ["DELETE", "/Fotos/perro%20%C3%B1.txt"], ["MKCOL", "/Fotos/x"], ["DELETE", "/Esclusa/"]] as const) {
    assert.equal((await pedir(metodo, ruta, metodo === "PUT" ? "x" : undefined)).codigo, 403, `${metodo} ${ruta}`);
  }
  assert.equal((await pedir("COPY", "/Fotos/perro%20%C3%B1.txt", undefined, { Destination: "/Esclusa/perro.txt" })).codigo, 201);
});

test("el texto que copia la cápsula llega a la app, y nada más se puede hacer con esa dirección", async () => {
  assert.equal((await pedir("PUT", "/.portapapeles", "ñandú\ndos")).codigo, 204);
  assert.equal(copiado, "ñandú\ndos");
  assert.equal((await pedir("PUT", "/.portapapeles", "")).codigo, 204);
  assert.equal(copiado, "ñandú\ndos");
  assert.equal((await pedir("GET", "/.portapapeles")).codigo, 404);
  assert.equal((await pedir("PUT", "/.portapapeles", "x", { Origin: "http://malo.example" })).codigo, 403);
  assert.equal((await pedir("PUT", "/.portapapeles", Buffer.alloc(5 * 1024 ** 2, 97))).codigo, 413);
  assert.equal(copiado, "ñandú\ndos");
});

test("nadie se sale de las carpetas compartidas", async () => {
  for (const ruta of ["/Esclusa/..%2fsecreto.txt", "/Esclusa/%2e%2e/secreto.txt", "/..%2f..%2fetc%2fpasswd", "/Esclusa/%5c..%5csecreto.txt", "/Esclusa/%00", "/Esclusa/%zz"]) {
    assert.equal((await pedir("GET", ruta)).codigo, 400, ruta);
  }
  assert.equal((await pedir("GET", "/Nada/")).codigo, 404);
  if (process.platform !== "win32") {
    assert.equal((await pedir("GET", "/Esclusa/escape/secreto.txt")).codigo, 403);
    assert.equal((await pedir("PUT", "/Esclusa/escape/nuevo.txt", "x")).codigo, 403);
  }
  assert.throws(() => segmentos("/a/../b"));
});

test("solo entra el QEMU de esta cápsula, y nunca una página web", async () => {
  assert.equal((await pedir("GET", "/", undefined, { Host: `127.0.0.1:${servidor.puerto}` })).codigo, 403);
  assert.equal((await pedir("GET", "/", undefined, { Origin: "https://ejemplo.com" })).codigo, 403);
  permitido = process.ppid;
  assert.equal((await pedir("GET", "/")).codigo, 403);
  permitido = process.pid;
  assert.equal((await pedir("GET", "/")).codigo, 200);
});

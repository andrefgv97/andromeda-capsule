import assert from "node:assert/strict";
import { PassThrough } from "node:stream";
import { test } from "node:test";
import { ErrorQMP, QMP } from "../fuentes/principal/qmp.ts";

/** Un QEMU de mentira: lo que recibe se lee en `ordenes`, y contesta cuando se le dice. */
function qemu() {
  const suSalida = new PassThrough(), suEntrada = new PassThrough();
  const ordenes: { execute: string; id: number }[] = [];
  suEntrada.setEncoding("utf8").on("data", (texto: string) => {
    for (const linea of texto.split("\n")) if (linea) ordenes.push(JSON.parse(linea));
  });
  return { qmp: new QMP(suSalida, suEntrada), ordenes, dice: (x: object) => suSalida.write(`${JSON.stringify(x)}\n`), cierra: () => suSalida.end() };
}
const respiro = () => new Promise((bien) => setImmediate(() => setImmediate(bien)));

test("las órdenes van de una en una", async () => {
  const { qmp, ordenes, dice } = qemu();
  dice({ QMP: {} });
  await respiro();
  dice({ return: {}, id: ordenes[0]!.id });
  await qmp.listo;
  const una = qmp.pedir("query-balloon"), otra = qmp.pedir("stop");
  await respiro();
  assert.deepEqual(ordenes.map((x) => x.execute), ["qmp_capabilities", "query-balloon"]);
  dice({ event: "BALLOON_CHANGE", data: {} });
  dice({ return: { actual: 7 }, id: ordenes[1]!.id });
  assert.deepEqual(await una, { actual: 7 });
  await respiro();
  assert.equal(ordenes[2]!.execute, "stop");
  dice({ error: { class: "GenericError", desc: "no" } });
  await assert.rejects(otra, new ErrorQMP("GenericError", "no"));
});

test("si QEMU se cierra, todo lo pendiente falla", async () => {
  const { qmp, dice, cierra } = qemu();
  dice({ QMP: {} });
  const ordenes = [qmp.pedir("stop"), qmp.pedir("cont")];
  cierra();
  for (const orden of ordenes) await assert.rejects(orden, /cerró/);
  await assert.rejects(qmp.pedir("quit"), /cerró/);
  await assert.rejects(qmp.listo);
});

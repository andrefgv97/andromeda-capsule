import { app } from "electron";
import fs from "node:fs";
import type { Ajustes, Idioma, TemaID } from "../comun/tipos.ts";
import { fijarIdioma } from "./idioma.ts";
import { archivoAjustes, escribirEntero, leerJSON, marcaArranque } from "./rutas.ts";

const temas: readonly TemaID[] = ["sala", "nebulosa", "codigo", "steampunk", "sakura", "kintsugi", "vaporwave"];

export let ajustes: Ajustes;
/** La app se cerró sola la vez pasada: esta vez abre con el tema de fábrica y sin dibujo de fondo. */
export let arranqueSeguro = false;
let reloj: NodeJS.Timeout | null = null;

function limitar(valor: unknown, minimo: number, maximo: number, siNo: number): number {
  return typeof valor === "number" && Number.isFinite(valor) ? Math.min(maximo, Math.max(minimo, valor)) : siNo;
}

export function cargarAjustes(): void {
  const guardados = leerJSON<Partial<Ajustes>>(archivoAjustes) ?? {};
  const delSistema: Idioma = (app.getPreferredSystemLanguages()[0] ?? app.getLocale()).toLowerCase().startsWith("es") ? "es" : "en";
  ajustes = {
    idioma: guardados.idioma === "es" || guardados.idioma === "en" ? guardados.idioma : delSistema,
    tema: temas.includes(guardados.tema as TemaID) ? (guardados.tema as TemaID) : "sala",
    opacidadPaneles: limitar(guardados.opacidadPaneles, 0.25, 1, 0.8),
    fondoAnimado: guardados.fondoAnimado !== false,
    sonidos: guardados.sonidos !== false,
    actualizarSola: guardados.actualizarSola !== false,
  };
  // La marca se pone al abrir y se quita cuando la app lleva unos segundos sana o se cierra con normalidad. Si sigue
  // puesta, el arranque anterior terminó mal: se vuelve al tema de fábrica para que la persona pueda entrar.
  if (fs.existsSync(marcaArranque)) {
    arranqueSeguro = true;
    ajustes.tema = "sala";
  }
  fijarIdioma(ajustes.idioma);
  ponerAPrueba();
}

export function fijarAjustes(cambios: Partial<Ajustes>): void {
  const temaNuevo = cambios.tema !== undefined && cambios.tema !== ajustes.tema;
  if (cambios.tema && !temas.includes(cambios.tema)) delete cambios.tema;
  ajustes = { ...ajustes, ...cambios };
  ajustes.opacidadPaneles = limitar(ajustes.opacidadPaneles, 0.25, 1, 0.8);
  fijarIdioma(ajustes.idioma);
  escribirEntero(archivoAjustes, JSON.stringify(ajustes, null, 2));
  // Un tema recién elegido queda a prueba unos segundos.
  if (temaNuevo) ponerAPrueba();
}

export function quitarArranqueSeguro(): void {
  arranqueSeguro = false;
}

function ponerAPrueba(): void {
  try {
    fs.writeFileSync(marcaArranque, "");
  } catch {
    return;
  }
  if (reloj) clearTimeout(reloj);
  reloj = setTimeout(arranqueSano, 8000);
}

/** La app ya arrancó bien, o se cierra con normalidad. */
export function arranqueSano(): void {
  if (reloj) clearTimeout(reloj);
  reloj = null;
  fs.rmSync(marcaArranque, { force: true });
}

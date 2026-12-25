import type { Idioma } from "../comun/tipos.ts";

let actual: Idioma = "es";

export function fijarIdioma(idioma: Idioma): void {
  actual = idioma;
}

export function idiomaActual(): Idioma {
  return actual;
}

/** Texto en el idioma elegido. */
export function t(es: string, en: string): string {
  return actual === "es" ? es : en;
}

/** Un error con un mensaje escrito para la persona. */
export class Falla extends Error {}

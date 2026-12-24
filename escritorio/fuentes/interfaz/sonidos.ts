import { estado } from "./estado.ts";

const guardados = new Map<string, HTMLAudioElement>();

/** El clic de las palancas y los tonos Quindar de las transmisiones del Apolo. */
export function sonar(nombre: string): void {
  if (!estado.ajustes.sonidos || estado.prueba) return;
  let sonido = guardados.get(nombre);
  if (!sonido) {
    sonido = new Audio(`sonidos/${nombre}.wav`);
    sonido.volume = nombre === "palanca" ? 0.5 : 0.35;
    guardados.set(nombre, sonido);
  }
  sonido.currentTime = 0;
  void sonido.play().catch(() => {});
}

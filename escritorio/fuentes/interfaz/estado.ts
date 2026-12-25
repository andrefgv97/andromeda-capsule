import { useEffect, useReducer } from "preact/hooks";
import type { Accion, Acciones, Capsula, Estado, Puente } from "../comun/tipos.ts";
import { ACTIVOS } from "../comun/tipos.ts";

declare global {
  interface Window {
    andromeda: Puente;
  }
}

/** Una hoja abierta encima de la sala de control. */
export type Hoja = { tipo: "nueva" } | { tipo: "editar"; id: string } | { tipo: "manual" } | null;

export interface Pregunta {
  titulo: string;
  mensaje: string;
  boton: string;
  /** Lo que dice el otro botón, si no es Cancelar. */
  regresar: string | undefined;
  responder: (si: boolean) => void;
}

interface Local {
  seleccion: string | null;
  hoja: Hoja;
  pregunta: Pregunta | null;
  falla: string | null;
}

export let estado: Estado;
export const local: Local = { seleccion: null, hoja: null, pregunta: null, falla: null };
const oyentes = new Set<() => void>();
const avisar = () => oyentes.forEach((f) => f());

export async function arrancarEstado(): Promise<void> {
  estado = await window.andromeda.pedir("estado");
  local.seleccion = estado.capsulas[0]?.config.id ?? null;
  window.andromeda.alCambiar((nuevo) => {
    estado = nuevo;
    if (!nuevo.capsulas.some((c) => c.config.id === local.seleccion)) local.seleccion = nuevo.capsulas[0]?.config.id ?? null;
    avisar();
  });
  window.andromeda.alFallar((mensaje) => fijar({ falla: mensaje }));
}

/** Vuelve a dibujar el componente cada vez que cambia algo de la app. */
export function useEstado(): Estado {
  const [, repintar] = useReducer((x: number) => x + 1, 0);
  useEffect(() => {
    const f = () => repintar(undefined);
    oyentes.add(f);
    return () => void oyentes.delete(f);
  }, []);
  return estado;
}

export function fijar(cambios: Partial<Local>): void {
  Object.assign(local, cambios);
  avisar();
}

/** Texto en el idioma elegido. */
export const t = (es: string, en: string): string => (estado.ajustes.idioma === "es" ? es : en);

/** Pide algo al proceso principal; si falla, lo muestra. */
export async function pedir<A extends Accion>(accion: A, ...datos: Parameters<Acciones[A]>): Promise<ReturnType<Acciones[A]> | undefined> {
  try {
    return await window.andromeda.pedir(accion, ...datos);
  } catch (error) {
    fijar({ falla: (error as Error).message });
    return undefined;
  }
}

export function preguntar(titulo: string, mensaje: string, boton: string, regresar?: string): Promise<boolean> {
  return new Promise((responder) => fijar({ pregunta: { titulo, mensaje, boton, regresar, responder } }));
}

export const estaActiva = (c: Capsula): boolean => ACTIVOS.includes(c.estado);

export function textoEstado(c: Capsula): string {
  switch (c.estado) {
    case "tierra":
      if (c.desconectada) return t("Disco desconectado", "Disk disconnected");
      return c.suspendida ? t("Suspendida", "Suspended") : t("En tierra", "On the pad");
    case "arrancando":
      return t("Cuenta regresiva", "Countdown");
    case "restaurando":
      return t("Restaurando estado…", "Restoring state…");
    case "orbita":
      return t("En órbita", "In orbit");
    case "pausa":
      return t("En pausa", "On hold");
    case "apagando":
      return t("Reingresando…", "Re-entering…");
    case "suspendiendo":
      return t("Guardando estado…", "Saving state…");
  }
}

export const fecha = (cuando: number | string): string =>
  new Intl.DateTimeFormat(estado.ajustes.idioma === "es" ? "es-MX" : "en-US", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }).format(new Date(cuando));

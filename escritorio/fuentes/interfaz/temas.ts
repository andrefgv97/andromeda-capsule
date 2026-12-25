import type { Idioma, TemaID } from "../comun/tipos.ts";

/** Paleta, letras y material de cada tema: los mismos siete de la app para Mac. Solo cambia la apariencia. */
export interface Tema {
  id: TemaID;
  nombre: Record<Idioma, string>;
  fondo: string;
  panel: string;
  texto: string;
  textoSuave: string;
  grabado: string;
  acento: string;
  textoSobreAcento: string;
  peligro: string;
  exito: string;
  lectura: string;
  /** Familia y peso de los títulos y de los rótulos. */
  titulo: [string, number];
  rotulo: [string, number];
  metal: boolean;
  oscuro: boolean;
}

export const temas: Tema[] = [
  {
    id: "sala", nombre: { es: "Sala de control 1969", en: "Control Room 1969" },
    fondo: "#0c1214", panel: "#3b4844", texto: "#eae6d8", textoSuave: "#c9d1cc", grabado: "#eae6d8",
    acento: "#ffb23e", textoSobreAcento: "#1d1406", peligro: "#e5483b", exito: "#7df2a6", lectura: "#7df2a6",
    titulo: ["Sofia Sans Condensed", 900], rotulo: ["Jost", 500], metal: true, oscuro: true,
  },
  {
    id: "nebulosa", nombre: { es: "Nebulosa Andromeda", en: "Andromeda Nebula" },
    fondo: "#0b0b1e", panel: "#1c1745", texto: "#f1eeff", textoSuave: "#b8b0dd", grabado: "#d9d1ff",
    acento: "#22d3ee", textoSobreAcento: "#04161c", peligro: "#ff5c7a", exito: "#7cf0c8", lectura: "#22d3ee",
    titulo: ["Bodoni Moda", 700], rotulo: ["Sofia Sans Condensed", 600], metal: false, oscuro: true,
  },
  {
    id: "codigo", nombre: { es: "Lluvia de código", en: "Code Rain" },
    fondo: "#020a04", panel: "#072312", texto: "#c9ffd8", textoSuave: "#74d493", grabado: "#9cffb9",
    acento: "#3dff7e", textoSobreAcento: "#021208", peligro: "#ff5050", exito: "#3dff7e", lectura: "#3dff7e",
    titulo: ["DejaVu Mono", 700], rotulo: ["DejaVu Mono", 400], metal: false, oscuro: true,
  },
  {
    id: "steampunk", nombre: { es: "Steampunk", en: "Steampunk" },
    fondo: "#1c130b", panel: "#4a3321", texto: "#f7e8c9", textoSuave: "#d1b88e", grabado: "#f3d69c",
    acento: "#e2a43b", textoSobreAcento: "#1f1206", peligro: "#d4472c", exito: "#9dd47c", lectura: "#f3c66e",
    titulo: ["Cinzel", 800], rotulo: ["Cinzel", 600], metal: true, oscuro: true,
  },
  {
    id: "sakura", nombre: { es: "Sakura", en: "Sakura" },
    fondo: "#fdeff3", panel: "#ffffff", texto: "#3a2331", textoSuave: "#7a546e", grabado: "#6e3a58",
    acento: "#c92f66", textoSobreAcento: "#ffffff", peligro: "#c8323c", exito: "#1f8a5c", lectura: "#f7a8c6",
    titulo: ["Shippori Mincho", 800], rotulo: ["Shippori Mincho", 500], metal: false, oscuro: false,
  },
  {
    id: "kintsugi", nombre: { es: "Kintsugi", en: "Kintsugi" },
    fondo: "#111111", panel: "#1d1d1d", texto: "#f3efe6", textoSuave: "#b8b1a2", grabado: "#e7c66e",
    acento: "#d8ad4e", textoSobreAcento: "#1a1305", peligro: "#cc4a3c", exito: "#8ccba1", lectura: "#e7c66e",
    titulo: ["Shippori Mincho", 800], rotulo: ["Shippori Mincho", 500], metal: false, oscuro: true,
  },
  {
    id: "vaporwave", nombre: { es: "Vaporwave", en: "Vaporwave" },
    fondo: "#1a0b2e", panel: "#2c1552", texto: "#fff2ff", textoSuave: "#d9bbf5", grabado: "#ffbdf2",
    acento: "#ff71ce", textoSobreAcento: "#22062f", peligro: "#ff4f6d", exito: "#05ffa1", lectura: "#01cdfe",
    titulo: ["Barlow Condensed", 800], rotulo: ["Barlow Condensed", 600], metal: false, oscuro: true,
  },
];

export const temaDe = (id: TemaID): Tema => temas.find((x) => x.id === id) ?? temas[0]!;

/** Pone los colores y las letras del tema como variables de CSS. */
export function aplicarTema(id: TemaID, opacidad: number): void {
  const tema = temaDe(id);
  const raiz = document.documentElement;
  raiz.dataset.tema = tema.id;
  raiz.dataset.metal = String(tema.metal);
  raiz.dataset.modo = tema.oscuro ? "oscuro" : "claro";
  raiz.style.colorScheme = tema.oscuro ? "dark" : "light";
  const variables: Record<string, string> = {
    fondo: tema.fondo, panel: tema.panel, texto: tema.texto, "texto-suave": tema.textoSuave, grabado: tema.grabado,
    acento: tema.acento, "texto-sobre-acento": tema.textoSobreAcento, peligro: tema.peligro, exito: tema.exito, lectura: tema.lectura,
    "letra-titulo": `"${tema.titulo[0]}"`, "peso-titulo": String(tema.titulo[1]),
    "letra-rotulo": `"${tema.rotulo[0]}"`, "peso-rotulo": String(tema.rotulo[1]),
    opacidad: String(opacidad),
  };
  for (const [nombre, valor] of Object.entries(variables)) raiz.style.setProperty(`--${nombre}`, valor);
  window.andromeda.colorVentana(tema.fondo, tema.texto, tema.oscuro);
}

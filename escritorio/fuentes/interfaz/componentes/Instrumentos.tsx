import type { ComponentChildren } from "preact";
import { useEffect, useId, useRef, useState } from "preact/hooks";
import * as formato from "../../comun/formato.ts";
import { t } from "../estado.ts";
import { sonar } from "../sonidos.ts";

/** Lámina de consola con grano, bisel y, en los temas de metal, sus cuatro tornillos. */
export function Panel(p: { children: ComponentChildren; clase?: string; etiqueta?: string }) {
  return (
    <section class={`panel ${p.clase ?? ""}`} aria-label={p.etiqueta}>
      <Tornillos />
      {p.children}
    </section>
  );
}

export function Tornillos() {
  return (
    <span class="tornillos" aria-hidden="true">
      <i /><i /><i /><i />
    </span>
  );
}

/** Rótulo grabado, como las etiquetas de una consola. */
export function Rotulo(p: { children: ComponentChildren; nivel?: 2 | 3 }) {
  const Etiqueta = p.nivel === 3 ? "h3" : "h2";
  return <Etiqueta class="rotulo">{p.children}</Etiqueta>;
}

export function Boton(p: {
  children: ComponentChildren;
  tono?: "principal" | "normal" | "peligro";
  expandir?: boolean;
  desactivado?: boolean;
  ayuda?: string;
  clase?: string;
  alPulsar: () => void;
}) {
  return (
    <button type="button" class={`boton ${p.tono ?? "normal"} ${p.expandir ? "expandir" : ""} ${p.clase ?? ""}`}
      disabled={p.desactivado} title={p.ayuda} onClick={p.alPulsar}>
      {p.children}
    </button>
  );
}

/** Interruptor de palanca con su luz testigo. */
export function Palanca(p: { children: ComponentChildren; encendida: boolean; desactivada?: boolean; ayuda?: string; alCambiar: (encendida: boolean) => void }) {
  return (
    <button type="button" role="switch" aria-checked={p.encendida} class="interruptor" disabled={p.desactivada} title={p.ayuda}
      onClick={() => {
        sonar("palanca");
        p.alCambiar(!p.encendida);
      }}>
      <span class="palanca" aria-hidden="true"><i class="testigo" /><i class="tuerca" /><i class="vastago" /></span>
      <span>{p.children}</span>
    </button>
  );
}

export function Deslizador(p: { valor: number; minimo: number; maximo: number; paso: number; etiqueta: string; texto?: string; desactivado?: boolean; alCambiar: (valor: number) => void }) {
  const lleno = p.maximo > p.minimo ? ((p.valor - p.minimo) / (p.maximo - p.minimo)) * 100 : 0;
  return (
    <input type="range" class="deslizador" min={p.minimo} max={p.maximo} step={p.paso} value={p.valor} disabled={p.desactivado}
      aria-label={p.etiqueta} aria-valuetext={p.texto} style={{ "--lleno": `${lleno}%` }}
      onInput={(e) => p.alCambiar(Number(e.currentTarget.value))} />
  );
}

export function Eleccion<T extends string>(p: { valor: T; opciones: [T, string][]; etiqueta: string; alCambiar: (valor: T) => void }) {
  return (
    <select class="eleccion" aria-label={p.etiqueta} value={p.valor} onChange={(e) => p.alCambiar(e.currentTarget.value as T)}>
      {p.opciones.map(([valor, nombre]) => <option key={valor} value={valor}>{nombre}</option>)}
    </select>
  );
}

/** Dos o tres opciones a la vista, como un selector de posiciones. */
export function Posiciones<T extends string>(p: { valor: T; opciones: [T, string][]; etiqueta: string; alCambiar: (valor: T) => void }) {
  const nombre = useId();
  return (
    <fieldset class="posiciones">
      <legend class="solo-lector">{p.etiqueta}</legend>
      {p.opciones.map(([valor, texto]) => (
        <label key={valor}>
          <input type="radio" name={nombre} checked={p.valor === valor} onChange={() => p.alCambiar(valor)} />
          <span>{texto}</span>
        </label>
      ))}
    </fieldset>
  );
}

/** Botón de abortar bajo una tapa: primero se levanta la tapa y luego se pulsa. */
export function BotonAbortar(p: { alAbortar: () => void }) {
  const [abierta, setAbierta] = useState(false);
  const boton = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (!abierta) return;
    boton.current?.focus();
    const reloj = setTimeout(() => setAbierta(false), 4500);
    return () => clearTimeout(reloj);
  }, [abierta]);
  return (
    <div class={`abortar ${abierta ? "abierta" : ""}`}>
      <button ref={boton} type="button" class="boton peligro" disabled={!abierta} onClick={() => {
        setAbierta(false);
        p.alAbortar();
      }}>{t("Abortar", "Abort")}</button>
      {!abierta || <span class="solo-lector" role="status">{t("Tapa levantada", "Cover lifted")}</span>}
      <button type="button" class="tapa" tabIndex={abierta ? -1 : 0} aria-hidden={abierta}
        aria-label={t("Levantar la tapa de abortar", "Lift the abort cover")}
        title={t("Levanta la tapa para poder abortar: corta la corriente de la cápsula", "Lift the cover to abort: it cuts the capsule's power")}
        onClick={() => {
          sonar("palanca");
          setAbierta(true);
        }} />
    </div>
  );
}

/** Lámpara del panel de anunciadores: se enciende con el color de su estado. */
export function Anunciador(p: { children: ComponentChildren; activo: boolean; color: "exito" | "acento" | "peligro" | "lectura"; parpadea?: boolean }) {
  return (
    <span class={`anunciador ${p.activo ? "encendido" : ""} ${p.activo && p.parpadea ? "parpadea" : ""}`} data-color={p.color}
      aria-hidden={!p.activo}>
      {p.children}
    </span>
  );
}

/** Lectura de telemetría: número de fósforo sobre vidrio oscuro. */
export function Lectura(p: { etiqueta: string; valor: string }) {
  return (
    <div class="lectura">
      <span class="rotulo">{p.etiqueta}</span>
      <output>{p.valor}</output>
    </div>
  );
}

/** Medidor de aguja: cuánta RAM le presta la computadora a la cápsula. */
export function MedidorOxigeno(p: { fraccion: number; usada: number | null; valor: string; detalle: string }) {
  const giro = (f: number) => -120 + 240 * Math.min(1, Math.max(0, f));
  const punto = (grados: number, radio: number) => {
    const rad = ((grados - 90) * Math.PI) / 180;
    return [130 + Math.cos(rad) * radio, 130 + Math.sin(rad) * radio] as const;
  };
  const arco = (desde: number, hasta: number, radio: number) => {
    const [x1, y1] = punto(desde, radio);
    const [x2, y2] = punto(hasta, radio);
    return `M${x1} ${y1}A${radio} ${radio} 0 ${hasta - desde > 180 ? 1 : 0} 1 ${x2} ${y2}`;
  };
  return (
    <div class="medidor" role="img" aria-label={`${t("RAM prestada a la cápsula", "RAM lent to the capsule")}: ${p.valor} ${p.detalle}`}>
      <div class="aro" />
      <div class="caratula" />
      <svg viewBox="0 0 260 260" aria-hidden="true">
        <path d={arco(-120, -60, 104)} class="zona" />
        {p.usada !== null && <path d={arco(-120, Math.max(-119, giro(p.usada)), 93)} class="usada" />}
        {Array.from({ length: 25 }, (_, i) => {
          const mayor = i % 6 === 0;
          const angulo = giro(i / 24);
          const [x1, y1] = punto(angulo, 108);
          const [x2, y2] = punto(angulo, mayor ? 94 : 101);
          const [x, y] = punto(angulo, 78);
          return (
            <g key={i}>
              <line x1={x1} y1={y1} x2={x2} y2={y2} class={mayor ? "mayor" : ""} />
              {mayor && <text x={x} y={y + 4}>{Math.round((i / 24) * 100)}</text>}
            </g>
          );
        })}
        <text x="130" y="196" class="valor">{p.valor}</text>
        <text x="130" y="213" class="detalle">{p.detalle}</text>
        <g class="aguja" style={{ transform: `rotate(${giro(p.fraccion)}deg)` }}>
          <polygon points="126.500,130 129,34 131,34 133.500,130 132.600,152 127.400,152" />
        </g>
      </svg>
      <i class="cubo" />
      <i class="reflejo" />
    </div>
  );
}

export function TiempoMision(p: { inicio: number | null }) {
  const [, tic] = useState(0);
  useEffect(() => {
    const reloj = setInterval(() => tic((x) => x + 1), 1000);
    return () => clearInterval(reloj);
  }, []);
  const s = p.inicio === null ? null : Math.max(0, Math.floor((Date.now() - p.inicio) / 1000));
  const dos = (n: number) => String(n).padStart(2, "0");
  return (
    <span class="tiempo" role="timer" aria-label={t("Tiempo de misión", "Mission elapsed time")}>
      {s === null ? "T+ --:--:--" : `T+ ${dos(Math.floor(s / 3600))}:${dos(Math.floor(s / 60) % 60)}:${dos(s % 60)}`}
    </span>
  );
}

/** T−3, T−2, T−1… ¡despegue! Aparece sobre la pantalla al lanzar. */
export function CuentaRegresiva(p: { lanzamiento: number }) {
  const [paso, setPaso] = useState(() => Math.floor((Date.now() - p.lanzamiento) / 900));
  useEffect(() => {
    if (paso > 4) return;
    const reloj = setTimeout(() => setPaso(paso + 1), Math.max(0, p.lanzamiento + (paso + 1) * 900 - Date.now()));
    return () => clearTimeout(reloj);
  }, [paso]);
  if (paso > 4) return null;
  return (
    <div class={`cuenta ${paso === 4 ? "sale" : ""}`} aria-hidden="true">
      <span>{["T−3", "T−2", "T−1"][paso] ?? t("¡Despegue!", "Liftoff!")}</span>
    </div>
  );
}

/** Lo que se copia y se pega en una terminal. */
export function Comando(p: { texto: string }) {
  const [copiado, setCopiado] = useState(false);
  return (
    <div class="comando">
      <code>{p.texto}</code>
      <Boton alPulsar={() => {
        void window.andromeda.pedir("copiar", p.texto);
        setCopiado(true);
      }}>{copiado ? t("Copiado", "Copied") : t("Copiar", "Copy")}</Boton>
    </div>
  );
}

export const memoria = formato.memoria;

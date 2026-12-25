import { useEffect, useRef, useState } from "preact/hooks";
import type { Capsula } from "../../comun/tipos.ts";
import { Compuerta } from "../componentes/Compuerta.tsx";
import { Boton, TiempoMision } from "../componentes/Instrumentos.tsx";
import { estado, t } from "../estado.ts";
import { soltar, traeArchivos } from "../vistas/PanelEsclusa.tsx";
import type { CursorRemoto } from "./rfb.ts";
import { codigos, combinaciones } from "./teclas.ts";
import type { Aviso, Orden } from "./trabajador.ts";

export interface MandosPantalla {
  pantallaCompleta(): void;
  combinacion(teclas: string[]): void;
  enfocar(): void;
}

let siguienteClave = 1;

/** Pide al proceso principal el puerto por donde llega la pantalla de una cápsula. */
function pedirPuerto(id: string, senal: AbortSignal): Promise<MessagePort> {
  const clave = siguienteClave++;
  return new Promise((bien) => {
    addEventListener("message", (e: MessageEvent<{ andromedaPantalla?: number }>) => {
      if (e.source === window && e.data?.andromedaPantalla === clave && e.ports[0]) bien(e.ports[0]);
    }, { signal: senal });
    window.andromeda.pedirPantalla(id, clave);
  });
}

/** La pantalla de la cápsula, con su teclado, su puntero, su portapapeles y la resolución siguiendo a la ventana. */
export function Pantalla({ capsula: c, mandos }: { capsula: Capsula; mandos: { current: MandosPantalla | null } }) {
  const marco = useRef<HTMLDivElement>(null);
  const caja = useRef<HTMLDivElement>(null);
  const [fase, setFase] = useState<"esperando" | "viva" | "cortada">("esperando");
  const [intento, setIntento] = useState(0);
  const [completa, setCompleta] = useState(false);
  const [encima, setEncima] = useState(false);
  const config = useRef(c.config);
  config.current = c.config;
  const id = c.config.id;
  const conPantalla = c.inicio !== null || c.estado === "pausa" || c.estado === "orbita" || c.estado === "suspendiendo";

  useEffect(() => {
    if (!conPantalla) return;
    const alMarco = marco.current!;
    const dentro = caja.current!;
    const fin = new AbortController();
    const hilo = new Worker("pantalla.js", { type: "module", name: "Pantalla" });
    const mandar = (orden: Orden, traspaso: Transferable[] = []) => hilo.postMessage(orden, traspaso);
    const lienzo = document.createElement("canvas");
    lienzo.className = "lienzo";
    dentro.prepend(lienzo);
    let remoto = { ancho: 0, alto: 0 };
    let cursor: string | null = null;
    let absoluto = false;

    // MARK: Tamaño

    /** Cuántos puntos de la pantalla real ocupa cada píxel de la cápsula: siempre enteros, para que se vea nítida. */
    const grosor = () => (devicePixelRatio <= 1.5 ? 1 : 2);
    const acomodar = () => {
      if (!remoto.ancho) return;
      const natural = grosor() / devicePixelRatio;
      const cabe = Math.min(dentro.clientWidth / remoto.ancho, dentro.clientHeight / remoto.alto);
      // Si la cápsula ya sigue a la ventana, se pinta a su tamaño exacto; si no, se estira hasta llenar.
      const exacta = config.current.pantallaAdaptable && cabe >= natural && cabe < natural * 1.04;
      const escala = exacta ? natural : cabe;
      lienzo.style.width = `${remoto.ancho * escala}px`;
      lienzo.style.height = `${remoto.alto * escala}px`;
      lienzo.style.imageRendering = Number.isInteger(escala * devicePixelRatio) ? "pixelated" : "auto";
    };
    let relojTamano: ReturnType<typeof setTimeout> | undefined;
    const pedirTamano = () => {
      acomodar();
      if (!config.current.pantallaAdaptable) return;
      clearTimeout(relojTamano);
      relojTamano = setTimeout(() => {
        const factor = devicePixelRatio / grosor();
        const ancho = Math.floor((dentro.clientWidth * factor) / 8) * 8;
        const alto = Math.floor((dentro.clientHeight * factor) / 2) * 2;
        if (ancho >= 640 && alto >= 400 && (ancho !== remoto.ancho || alto !== remoto.alto)) mandar({ tipo: "tamano", ancho, alto });
      }, 220);
    };
    const vigia = new ResizeObserver(pedirTamano);
    vigia.observe(dentro);

    // MARK: Teclado

    const abajo = new Set<string>();
    let luces: number | null = null;
    let ultimaLuz = 0;
    let controlEnDuda: { codigo: string; reloj: ReturnType<typeof setTimeout> } | null = null;
    /** Están apretadas Ctrl y Alt, y nada más: al soltarlas, el teclado regresa a la app. */
    let porSalir = false;
    const tecla = (nombre: string, bajar: boolean) => {
      const codigo = codigos[nombre];
      if (codigo === undefined) return;
      if (bajar) abajo.add(nombre);
      else abajo.delete(nombre);
      mandar({ tipo: "tecla", codigo, abajo: bajar });
    };
    const soltarTodas = () => {
      for (const nombre of [...abajo]) tecla(nombre, false);
    };
    /** Bloq Mayús y Bloq Num se cambian fuera de la cápsula: antes de escribir se ponen igual que en tu teclado. */
    const igualarLuces = (e: KeyboardEvent) => {
      if (luces === null || Date.now() - ultimaLuz < 400 || e.code === "CapsLock" || e.code === "NumLock") return;
      for (const [nombre, bit] of [["CapsLock", 4], ["NumLock", 2]] as const) {
        if (e.getModifierState(nombre) !== Boolean(luces & bit)) {
          ultimaLuz = Date.now();
          tecla(nombre, true);
          tecla(nombre, false);
        }
      }
    };
    const alBajar = (e: KeyboardEvent) => {
      e.preventDefault();
      e.stopPropagation();
      if (e.code === "F11" && !e.ctrlKey && !e.altKey && !document.fullscreenElement && !config.current.atajosDelSistema) return;
      // En Windows, AltGr llega como Ctrl izquierdo y luego Alt derecho: ese Ctrl no es de la persona.
      if (controlEnDuda) {
        clearTimeout(controlEnDuda.reloj);
        controlEnDuda = null;
        if (e.code !== "AltRight") tecla("ControlLeft", true);
      }
      if (estado.plataforma === "win32" && e.code === "ControlLeft" && !e.repeat && !abajo.has("ControlLeft")) {
        controlEnDuda = {
          codigo: e.code,
          reloj: setTimeout(() => {
            controlEnDuda = null;
            tecla("ControlLeft", true);
          }, 25),
        };
        return;
      }
      igualarLuces(e);
      tecla(e.code, true);
      porSalir = !document.fullscreenElement && abajo.size === 2 && [...abajo].some((x) => x.startsWith("Control")) && abajo.has("AltLeft");
    };
    const alSubir = (e: KeyboardEvent) => {
      e.preventDefault();
      e.stopPropagation();
      if (controlEnDuda && e.code === "ControlLeft") {
        clearTimeout(controlEnDuda.reloj);
        controlEnDuda = null;
        tecla("ControlLeft", true);
      }
      // Windows solo avisa de Impr Pant al soltarla.
      if (e.code === "PrintScreen" && !abajo.has(e.code)) tecla(e.code, true);
      if (abajo.has(e.code)) tecla(e.code, false);
      if (porSalir) {
        porSalir = false;
        document.querySelector<HTMLElement>(".mandos .boton:enabled")?.focus();
      }
    };

    // MARK: Puntero

    let botones = 0;
    let rueda = 0;
    const mover = (e: PointerEvent | WheelEvent, mascara = botones) => {
      if (!remoto.ancho) return;
      const r = lienzo.getBoundingClientRect();
      mandar({
        tipo: "puntero",
        x: Math.round(((e.clientX - r.left) * remoto.ancho) / r.width),
        y: Math.round(((e.clientY - r.top) * remoto.alto) / r.height),
        botones: mascara,
      });
    };
    const boton = (e: PointerEvent) => [1, 2, 4][e.button] ?? 0;
    const alPulsar = (e: PointerEvent) => {
      e.preventDefault();
      dentro.focus({ preventScroll: true });
      lienzo.setPointerCapture(e.pointerId);
      botones |= boton(e);
      mover(e);
    };
    const alSoltar = (e: PointerEvent) => {
      botones &= ~boton(e);
      mover(e);
    };
    const alRodar = (e: WheelEvent) => {
      e.preventDefault();
      rueda += e.deltaMode === 1 ? e.deltaY * 33 : e.deltaY;
      const pasos = Math.trunc(rueda / 60);
      if (pasos === 0) return;
      rueda -= pasos * 60;
      const giro = pasos < 0 ? 8 : 16;
      for (let i = 0; i < Math.min(8, Math.abs(pasos)); i++) {
        mover(e, botones | giro);
        mover(e);
      }
    };
    const pintarCursor = () => {
      // Con un sistema que ya usa el puntero y no manda su dibujo, la cápsula pinta el suyo: aquí se esconde.
      lienzo.style.cursor = cursor ?? (absoluto ? "none" : "default");
    };

    // MARK: Portapapeles

    let conocido = "";
    let ultimaOferta: string | null = null;
    const ofrecer = async () => {
      if (!config.current.portapapeles || !document.hasFocus()) return;
      const texto = await window.andromeda.pedir("leerPortapapeles");
      if (!texto || texto === conocido || texto === ultimaOferta) return;
      ultimaOferta = texto;
      const deUnix = texto.replace(/\r\n?/g, "\n");
      mandar({ tipo: "ofrecer", texto: config.current.sistema === "windows" ? deUnix.replace(/\n/g, "\r\n") : deUnix });
    };

    hilo.onmessage = ({ data }: MessageEvent<Aviso>) => {
      switch (data.tipo) {
        case "lista":
          setTimeout(pedirTamano, 100);
          void ofrecer();
          break;
        case "tamano":
          remoto = { ancho: data.ancho, alto: data.alto };
          dentro.dataset.resolucion = `${data.ancho}x${data.alto}`;
          acomodar();
          // Al arrancar, el firmware y el sistema cambian de resolución: se vuelve a pedir la de la ventana.
          pedirTamano();
          break;
        case "primerCuadro":
          setFase("viva");
          break;
        case "cursor":
          cursor = dibujarCursor(data.cursor);
          pintarCursor();
          break;
        case "puntero":
          absoluto = data.absoluto;
          if (!absoluto) cursor = null;
          pintarCursor();
          break;
        case "luces":
          luces = data.encendidas;
          break;
        case "agente":
          dentro.dataset.agente = String(data.presente);
          if (data.presente) {
            ultimaOferta = null;
            void ofrecer();
          }
          break;
        case "portapapeles": {
          if (!config.current.portapapeles) break;
          const texto = data.texto.replace(/\r\n?/g, "\n");
          conocido = estado.plataforma === "win32" ? texto.replace(/\n/g, "\r\n") : texto;
          void window.andromeda.pedir("copiar", conocido);
          break;
        }
        case "medida":
          dentro.dataset.medida = JSON.stringify(data);
          break;
        case "cerrada":
          // Mientras la cápsula siga en órbita se vuelve a conectar sola.
          setFase("cortada");
          setTimeout(() => {
            if (!fin.signal.aborted) setIntento((x) => x + 1);
          }, 700);
          break;
      }
    };

    const o = { signal: fin.signal };
    dentro.addEventListener("keydown", alBajar, o);
    dentro.addEventListener("keyup", alSubir, o);
    dentro.addEventListener("blur", soltarTodas, o);
    dentro.addEventListener("focus", () => void ofrecer(), o);
    addEventListener("focus", () => void ofrecer(), o);
    addEventListener("blur", soltarTodas, o);
    lienzo.addEventListener("pointermove", (e) => mover(e), o);
    lienzo.addEventListener("pointerdown", alPulsar, o);
    lienzo.addEventListener("pointerup", alSoltar, o);
    lienzo.addEventListener("pointercancel", alSoltar, o);
    lienzo.addEventListener("wheel", alRodar, { signal: fin.signal, passive: false });
    lienzo.addEventListener("contextmenu", (e) => e.preventDefault(), o);
    dentro.addEventListener("medir", () => mandar({ tipo: "medir" }), o);

    mandos.current = {
      pantallaCompleta() {
        void alMarco.requestFullscreen({ navigationUI: "hide" }).then(async () => {
          dentro.focus({ preventScroll: true });
          // Con el teclado prestado, Alt+Tab y la tecla Windows van a la cápsula; Esc sostenida regresa.
          if (config.current.atajosDelSistema) await teclado()?.lock?.().catch(() => {});
        });
      },
      combinacion(teclas) {
        for (const nombre of teclas) tecla(nombre, true);
        setTimeout(() => {
          for (const nombre of [...teclas].reverse()) tecla(nombre, false);
        }, 60);
        dentro.focus({ preventScroll: true });
      },
      enfocar: () => dentro.focus({ preventScroll: true }),
    };
    const alCambiarCompleta = () => {
      const si = document.fullscreenElement === alMarco;
      setCompleta(si);
      if (!si) teclado()?.unlock?.();
      pedirTamano();
    };
    document.addEventListener("fullscreenchange", alCambiarCompleta, o);

    void pedirPuerto(id, fin.signal).then((puerto) => {
      if (fin.signal.aborted) {
        puerto.close();
        return;
      }
      const suelto = lienzo.transferControlToOffscreen();
      mandar({ tipo: "iniciar", lienzo: suelto, puerto }, [suelto, puerto]);
      if (!document.querySelector("dialog[open]")) dentro.focus({ preventScroll: true });
    });

    return () => {
      fin.abort();
      vigia.disconnect();
      clearTimeout(relojTamano);
      hilo.terminate();
      lienzo.remove();
      mandos.current = null;
    };
  }, [id, conPantalla, intento]);

  return (
    <div ref={marco} class={`pantalla ${completa ? "completa" : ""}`}
      onDragOver={(e) => {
        if (!c.config.esclusa || !traeArchivos(e)) return;
        e.preventDefault();
        setEncima(true);
      }}
      onDragLeave={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget as Node | null)) setEncima(false);
      }}
      onDrop={(e) => {
        setEncima(false);
        if (c.config.esclusa) soltar(e, id);
      }}>
      <div ref={caja} class="vidrio" tabIndex={0} role="application" aria-label={t(`Pantalla de ${c.config.nombre}. Recibe todas las teclas; Ctrl + Alt, solas, regresan el teclado a la app.`, `${c.config.nombre}'s screen. It gets every key; Ctrl + Alt on their own give the keyboard back to the app.`)} />
      {fase === "esperando" && <p class="sin-imagen">{t("Esperando la señal de la cápsula…", "Waiting for the capsule's signal…")}</p>}
      {c.estado === "pausa" && <p class="velo">{t("En pausa", "On hold")}</p>}
      {c.estado === "suspendiendo" && <p class="velo">{t("Guardando la memoria de la cápsula…", "Saving the capsule's memory…")}</p>}
      {encima && (
        <div class="soltar-aqui" aria-hidden="true">
          <Compuerta abierta tamano={96} />
          <b class="titulo grande">{t("Suelta para mandar a la cápsula", "Drop to send to the capsule")}</b>
          <span>{t("Llega a la esclusa", "It lands in the airlock")}</span>
        </div>
      )}
      {completa && <BarraCompleta capsula={c} mandos={mandos} />}
    </div>
  );
}

interface TecladoPrestado {
  lock?: () => Promise<void>;
  unlock?: () => void;
}

const teclado = (): TecladoPrestado | undefined => (navigator as unknown as { keyboard?: TecladoPrestado }).keyboard;

/** A pantalla completa solo queda la cápsula; al llevar el puntero al borde de arriba aparece esta barra. */
function BarraCompleta({ capsula: c, mandos }: { capsula: Capsula; mandos: { current: MandosPantalla | null } }) {
  const [visible, setVisible] = useState(true);
  const barra = useRef<HTMLDivElement>(null);
  useEffect(() => {
    let reloj = setTimeout(() => setVisible(false), 4200);
    const alMover = (e: PointerEvent) => {
      if (e.clientY <= 2) {
        clearTimeout(reloj);
        setVisible(true);
      } else if (barra.current && e.clientY > barra.current.offsetHeight + 24 && !barra.current.querySelector("[popover]:popover-open")) {
        clearTimeout(reloj);
        reloj = setTimeout(() => setVisible(false), 700);
      }
    };
    addEventListener("pointermove", alMover, true);
    return () => {
      clearTimeout(reloj);
      removeEventListener("pointermove", alMover, true);
    };
  }, []);
  return (
    <div ref={barra} class={`barra-completa ${visible ? "visible" : ""}`} inert={!visible}>
      <TiempoMision inicio={c.inicio} />
      <span>{t("Lleva el puntero al borde de arriba para ver esta barra.", "Move the pointer to the top edge to see this bar.")}</span>
      <MenuTeclas mandos={mandos} />
      <Boton tono="principal" alPulsar={() => void document.exitFullscreen()}>{t("Salir de pantalla completa", "Exit full screen")}</Boton>
    </div>
  );
}

/** Las combinaciones que tu computadora se queda para ella, para mandarlas a la cápsula. */
export function MenuTeclas({ mandos }: { mandos: { current: MandosPantalla | null } }) {
  const menu = useRef<HTMLDivElement>(null);
  const boton = useRef<HTMLButtonElement>(null);
  const abrir = () => {
    const m = menu.current!;
    if (!m.togglePopover({ source: boton.current! })) return;
    const b = boton.current!.getBoundingClientRect();
    m.style.left = `${Math.min(b.left, innerWidth - m.offsetWidth - 12)}px`;
    m.style.top = b.top > innerHeight / 2 ? `${b.top - m.offsetHeight - 8}px` : `${b.bottom + 8}px`;
    m.querySelector("button")!.focus();
  };
  const alMoverse = (e: KeyboardEvent) => {
    const lista = [...menu.current!.querySelectorAll("button")];
    const aqui = lista.indexOf(document.activeElement as HTMLButtonElement);
    const a = { ArrowDown: aqui + 1, ArrowUp: aqui - 1, Home: 0, End: lista.length - 1 }[e.key];
    if (a === undefined) return;
    e.preventDefault();
    lista[(a + lista.length) % lista.length]!.focus();
  };
  return (
    <>
      <button ref={boton} type="button" class="boton normal" aria-haspopup="menu" onClick={abrir}
        title={t("Manda a la cápsula combinaciones que tu computadora se queda para ella.", "Sends the capsule key combinations your computer keeps for itself.")}>{t("Teclas", "Keys")}</button>
      <div ref={menu} popover="auto" role="menu" class="menu" aria-label={t("Teclas", "Keys")} onKeyDown={alMoverse}>
        {combinaciones.map((x) => (
          <button key={x.nombre.en} type="button" role="menuitem" onClick={() => {
            menu.current!.hidePopover();
            mandos.current?.combinacion(x.teclas);
          }}>{x.nombre[estado.ajustes.idioma]}</button>
        ))}
      </div>
    </>
  );
}

function dibujarCursor(c: CursorRemoto): string {
  const lienzo = document.createElement("canvas");
  lienzo.width = c.ancho;
  lienzo.height = c.alto;
  const ctx = lienzo.getContext("2d")!;
  const imagen = ctx.createImageData(c.ancho, c.alto);
  let visible = false;
  for (let i = 0; i < c.pixeles.length; i += 4) {
    imagen.data.set([c.pixeles[i + 2]!, c.pixeles[i + 1]!, c.pixeles[i]!, c.pixeles[i + 3]!], i);
    visible ||= c.pixeles[i + 3]! > 0;
  }
  if (!visible) return "none";
  ctx.putImageData(imagen, 0, 0);
  return `url(${lienzo.toDataURL("image/png")}) ${c.x} ${c.y}, default`;
}


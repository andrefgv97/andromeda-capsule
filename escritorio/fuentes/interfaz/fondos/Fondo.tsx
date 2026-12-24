import { useEffect, useRef } from "preact/hooks";
import type { TemaID } from "../../comun/tipos.ts";
import { dibujos } from "./dibujos.ts";

const inicio = performance.now();
const quieto = matchMedia("(prefers-reduced-motion: reduce)");

/** El fondo de la ventana: un dibujo por tema, a 30 cuadros por segundo o quieto. */
export function Fondo(p: { tema: TemaID; animado: boolean }) {
  const lienzo = useRef<HTMLCanvasElement>(null);
  useEffect(() => {
    const visible = lienzo.current!;
    const dibujo = dibujos[p.tema];
    const ctx = visible.getContext("2d", { alpha: false })!;
    let capas: { base: HTMLCanvasElement; frente: HTMLCanvasElement | null } | null = null;
    let pedido = 0;
    let ultimo = 0;
    let [w, h, escala] = [0, 0, 1];
    const animar = p.animado && !quieto.matches;

    const capa = (pintar: (c: CanvasRenderingContext2D, w: number, h: number) => void) => {
      const c = document.createElement("canvas");
      c.width = visible.width;
      c.height = visible.height;
      const x = c.getContext("2d")!;
      x.scale(escala, escala);
      pintar(x, w, h);
      return c;
    };
    const pintar = (t: number) => {
      if (!capas) return;
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      ctx.drawImage(capas.base, 0, 0);
      ctx.setTransform(escala, 0, 0, escala, 0, 0);
      dibujo.cuadro(ctx, w, h, t);
      if (capas.frente) {
        ctx.setTransform(1, 0, 0, 1, 0, 0);
        ctx.drawImage(capas.frente, 0, 0);
      }
    };
    const medir = () => {
      escala = Math.min(1.5, devicePixelRatio);
      w = Math.max(1, visible.clientWidth);
      h = Math.max(1, visible.clientHeight);
      visible.width = Math.round(w * escala);
      visible.height = Math.round(h * escala);
      capas = { base: capa(dibujo.base), frente: dibujo.frente ? capa(dibujo.frente) : null };
      pintar(animar ? (performance.now() - inicio) / 1000 : 40);
    };
    const seguir = (ahora: number) => {
      pedido = requestAnimationFrame(seguir);
      if (ahora - ultimo < 32 || document.hidden) return;
      ultimo = ahora;
      pintar((ahora - inicio) / 1000);
    };
    const vigia = new ResizeObserver(medir);
    vigia.observe(visible);
    void document.fonts.ready.then(medir);
    if (animar) pedido = requestAnimationFrame(seguir);
    return () => {
      vigia.disconnect();
      cancelAnimationFrame(pedido);
    };
  }, [p.tema, p.animado]);
  return <canvas ref={lienzo} class="fondo" aria-hidden="true" />;
}

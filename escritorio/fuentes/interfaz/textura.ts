import { Azar } from "./azar.ts";

/**
 * Grano fino para que ninguna superficie se vea plana. Son dos mosaicos de ruido (claro y oscuro) que las superficies
 * ponen encima de su color, con distinta fuerza.
 */
export function prepararGrano(): void {
  const lado = 160;
  const azar = new Azar(97);
  const ruido = Uint8Array.from({ length: lado * lado }, () => Math.floor(azar.real(0, 256)));
  const lienzo = document.createElement("canvas");
  lienzo.width = lado;
  lienzo.height = lado;
  const ctx = lienzo.getContext("2d")!;
  for (const [nombre, fuerza] of [["suave", 0.05], ["panel", 0.105], ["boton", 0.14], ["fuerte", 0.2]] as const) {
    const imagen = ctx.createImageData(lado, lado);
    for (let i = 0; i < ruido.length; i++) {
      // Lo claro aclara y lo oscuro oscurece, tanto más cuanto más lejos del gris medio.
      const v = (ruido[i]! - 127.5) / 127.5;
      const luz = v > 0 ? 255 : 0;
      imagen.data.set([luz, luz, luz, Math.round(Math.abs(v) * fuerza * 255)], i * 4);
    }
    ctx.putImageData(imagen, 0, 0);
    document.documentElement.style.setProperty(`--grano-${nombre}`, `url(${lienzo.toDataURL("image/png")})`);
  }
}

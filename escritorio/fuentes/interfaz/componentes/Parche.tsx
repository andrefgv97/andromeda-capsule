import { useId } from "preact/hooks";

/** Colores de hilo de un parche: hilo, banda, campo claro y oscuro, planeta claro y oscuro. */
const paletas = [
  ["#f2ead3", "#1f3a68", "#16264a", "#050a16", "#7fc1e8", "#1d4e89"],
  ["#ffd166", "#7a1f2b", "#2a1838", "#07040c", "#f4a261", "#b5562a"],
  ["#e9f5f2", "#2d6a4f", "#123629", "#05100c", "#95d5b2", "#2d6a4f"],
  ["#ffffff", "#3d2c8d", "#1f1545", "#07041a", "#c77dff", "#5a189a"],
  ["#ffe8d6", "#b23a48", "#262626", "#0a0a0a", "#ffb4a2", "#c9184a"],
  ["#f8f9fa", "#264653", "#123039", "#040b0e", "#e9c46a", "#e76f51"],
] as const;

/** Los colores salen del nombre (FNV-1a, igual que en la Mac): cada cápsula tiene los suyos en cualquier computadora. */
export function paletaDe(nombre: string): (typeof paletas)[number] {
  let huella = 1469598103934665603n;
  for (const byte of new TextEncoder().encode(nombre)) {
    huella = BigInt.asUintN(64, (huella ^ BigInt(byte)) * 1099511628211n);
  }
  return paletas[Number(huella % 6n)]!;
}

/** Parche bordado de cada misión: borde de hilo, banda con el nombre y un planeta con su órbita. */
export function Parche(p: { nombre: string; tamano: number; clase?: string }) {
  const id = useId().replace(/\W/g, "");
  const [hilo, banda, campoClaro, campoOscuro, planetaClaro, planetaOscuro] = paletaDe(p.nombre);
  const letras = [...p.nombre.toUpperCase()].slice(0, 18);
  const total = Math.min(210, letras.length * 14);
  const paso = letras.length > 1 ? total / (letras.length - 1) : 0;
  return (
    <svg class={`parche ${p.clase ?? ""}`} width={p.tamano} height={p.tamano} viewBox="0 0 200 200" aria-hidden="true">
      <defs>
        <radialGradient id={`c${id}`} cx="0.333" cy="0.25" r="0.67">
          <stop offset="0" stop-color={campoClaro} />
          <stop offset="1" stop-color={campoOscuro} />
        </radialGradient>
        <radialGradient id={`p${id}`} cx="0.35" cy="0.3" r="0.6">
          <stop offset="0" stop-color={planetaClaro} />
          <stop offset="1" stop-color={planetaOscuro} />
        </radialGradient>
        {/* Puntadas: rayitas en diagonal, claras y oscuras, sobre cada tela. */}
        <pattern id={`h${id}`} width="5" height="5" patternUnits="userSpaceOnUse" patternTransform="rotate(38)">
          <rect width="5" height="2.200" fill="#fff" opacity="0.10" />
          <rect y="2.700" width="5" height="1.600" fill="#000" opacity="0.20" />
        </pattern>
        <clipPath id={`r${id}`}><circle cx="100" cy="100" r="98" /></clipPath>
      </defs>
      <circle cx="100" cy="100" r="98" fill={hilo} />
      <circle cx="100" cy="100" r="94" fill="none" stroke="#000" stroke-opacity="0.35" stroke-width="6" stroke-dasharray="2.400 4.400" />
      <circle cx="100" cy="100" r="90" fill={banda} />
      <circle cx="100" cy="100" r="60" fill={`url(#c${id})`} stroke={hilo} stroke-opacity="0.8" stroke-width="3" />
      <g transform="rotate(-18 100 100)" fill="none" stroke={hilo} stroke-width="3.900" stroke-linecap="round">
        <path d="M46.800 100A53.200 19 0 0 1 153.200 100" opacity="0.85" />
      </g>
      <circle cx="100" cy="100" r="28" fill={`url(#p${id})`} />
      <g transform="rotate(-18 100 100)" fill="none" stroke={hilo} stroke-width="3.900" stroke-linecap="round">
        <path d="M46.800 100A53.200 19 0 0 0 153.200 100" />
      </g>
      {[[62, 67], [140, 67], [134, 140]].map(([x, y]) => <circle key={x} cx={x} cy={y} r="3.300" fill={hilo} />)}
      {p.tamano >= 56 && letras.map((letra, i) => (
        <text key={i} x="100" y="30.500" text-anchor="middle" fill={hilo} class="bordado" transform={`rotate(${-total / 2 + i * paso} 100 100)`}>{letra}</text>
      ))}
      <rect width="200" height="200" fill={`url(#h${id})`} clip-path={`url(#r${id})`} />
    </svg>
  );
}

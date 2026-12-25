import { useId } from "preact/hooks";

/** La marca de la app: un módulo de mando con escudo térmico, ventanilla y sonda de acoplamiento. */
export function IconoCapsula(p: { tamano: number }) {
  const id = useId().replace(/\W/g, "");
  return (
    <svg width={p.tamano} height={p.tamano} viewBox="0 0 100 100" aria-hidden="true" class="icono-capsula">
      <defs>
        <linearGradient id={`a${id}`} x1="15" x2="85" y1="40" y2="40" gradientUnits="userSpaceOnUse">
          <stop offset="0" stop-color="#f4f6f7" /><stop offset="0.5" stop-color="#b3bbc0" /><stop offset="1" stop-color="#59626a" />
        </linearGradient>
        <linearGradient id={`b${id}`} x1="33" x2="42" y1="42" y2="52" gradientUnits="userSpaceOnUse">
          <stop offset="0" stop-color="#5fb4e6" /><stop offset="1" stop-color="#0e2a45" />
        </linearGradient>
        <linearGradient id={`c${id}`} x1="50" x2="50" y1="70" y2="82" gradientUnits="userSpaceOnUse">
          <stop offset="0" stop-color="#d39a55" /><stop offset="1" stop-color="#6e4421" />
        </linearGradient>
      </defs>
      {/* La sonda se mete en la punta del cono para que quede unida. */}
      <rect x="47.500" y="7" width="5" height="10" fill="#9aa3a8" />
      <circle cx="50" cy="7" r="2.500" fill="#d7dcdf" />
      <path d="M12 70Q50 90 88 70Z" fill={`url(#c${id})`} stroke="#000" stroke-opacity="0.35" stroke-width="1.200" />
      <path d="M42 16H58L88 70H12Z" fill={`url(#a${id})`} stroke="#000" stroke-opacity="0.35" stroke-width="1.200" />
      <path d="M30.900 36H69.100M20.300 55H79.700" stroke="#000" stroke-opacity="0.22" stroke-width="1.200" />
      <path d="M33 44L41 42L42 50L33 52Z" fill={`url(#b${id})`} />
      <rect x="68.200" y="46.500" width="4" height="5" fill="#3e464c" />
    </svg>
  );
}

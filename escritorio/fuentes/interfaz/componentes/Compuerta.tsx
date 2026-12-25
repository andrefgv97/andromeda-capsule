/** La compuerta de la esclusa: su volante gira y se enciende cuando hay carga entrando. */
export function Compuerta(p: { abierta: boolean; tamano: number }) {
  const rayos = [0, 1, 2].map((i) => {
    const a = (i * 2 * Math.PI) / 3 - Math.PI / 2;
    return `M${23 + Math.cos(a) * 2.9} ${23 + Math.sin(a) * 2.9}L${23 + Math.cos(a) * 12} ${23 + Math.sin(a) * 12}`;
  });
  return (
    <span class={`compuerta ${p.abierta ? "abierta" : ""}`} style={{ width: `${p.tamano}px`, height: `${p.tamano}px` }} aria-hidden="true">
      <svg viewBox="0 0 46 46">
        <g class="volante" fill="none" stroke-width="2.400" stroke-linecap="round" stroke-linejoin="round">
          <circle cx="23" cy="23" r="12" />
          <circle cx="23" cy="23" r="2.900" />
          <path d={rayos.join("")} />
        </g>
      </svg>
    </span>
  );
}

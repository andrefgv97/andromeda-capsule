/** «8 GB», «1.5 GB». */
export function memoria(mb: number): string {
  return mb % 1024 === 0 ? `${mb / 1024} GB` : `${(mb / 1024).toFixed(1)} GB`;
}

/** Tamaños de archivos, en unidades decimales como las muestran las tiendas y los discos. */
export function bytes(n: number): string {
  if (n < 1000) return `${n} B`;
  const unidades = ["KB", "MB", "GB", "TB"];
  let valor = n;
  let i = -1;
  do {
    valor /= 1000;
    i += 1;
  } while (valor >= 999.5 && i < unidades.length - 1);
  return `${valor < 10 ? valor.toFixed(1) : Math.round(valor)} ${unidades[i]}`;
}

/** Compara versiones con puntos: positivo si `a` es más nueva que `b`. */
export function compararVersiones(a: string, b: string): number {
  const numeros = (v: string) => v.split(/[.+-]/).map((x) => Number.parseInt(x, 10) || 0);
  const x = numeros(a);
  const y = numeros(b);
  for (let i = 0; i < Math.max(x.length, y.length); i++) {
    const diferencia = (x[i] ?? 0) - (y[i] ?? 0);
    if (diferencia !== 0) return diferencia;
  }
  return 0;
}

/** Generador pseudoaleatorio con semilla (SplitMix64, el mismo de la app para Mac): los fondos se ven igual siempre. */
export class Azar {
  private estado: bigint;

  constructor(semilla: number) {
    this.estado = BigInt.asUintN(64, BigInt(semilla) * 0x9e3779b97f4a7c15n + 0x632be59bd9b4e019n);
  }

  entero(): bigint {
    this.estado = BigInt.asUintN(64, this.estado + 0x9e3779b97f4a7c15n);
    let z = this.estado;
    z = BigInt.asUintN(64, (z ^ (z >> 30n)) * 0xbf58476d1ce4e5b9n);
    z = BigInt.asUintN(64, (z ^ (z >> 27n)) * 0x94d049bb133111ebn);
    return z ^ (z >> 31n);
  }

  real(desde = 0, hasta = 1): number {
    return desde + (hasta - desde) * (Number(this.entero() >> 11n) / 2 ** 53);
  }
}

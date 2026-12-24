// Un cliente de VNC (RFB 3.8) hecho para hablar solo con el QEMU de esta misma computadora: píxeles sin comprimir,
// teclas por su código físico y la resolución que pida la ventana. El saludo ya lo hizo el puente.

export interface CursorRemoto {
  x: number;
  y: number;
  ancho: number;
  alto: number;
  /** Azul, verde, rojo y opacidad por píxel. */
  pixeles: Uint8Array;
}

export interface AvisosRFB {
  enviar(bytes: Uint8Array): void;
  tamano(ancho: number, alto: number): void;
  /** Un tramo de la pantalla, con sus renglones juntos: azul, verde, rojo y un byte de relleno por píxel. */
  tramo(x: number, y: number, ancho: number, alto: number, pixeles: Uint8Array): void;
  /** Ya llegaron todos los tramos de un cuadro. */
  cuadro(): void;
  cursor(cursor: CursorRemoto): void;
  /** El sistema de la cápsula ya usa el puntero de posición (la tableta USB). */
  puntero(absoluto: boolean): void;
  /** Luces del teclado de la cápsula: 1 bloq. despl., 2 bloq. núm., 4 bloq. mayús. */
  luces(encendidas: number): void;
  /** La cápsula tiene (o dejó de tener) su agente de portapapeles. */
  agente(presente: boolean): void;
  portapapeles(texto: string): void;
}

const enum Codigo {
  Crudo = 0,
  UltimoTramo = -224,
  Tamano = -223,
  CursorSimple = -239,
  CursorConAlfa = -314,
  TipoDePuntero = -257,
  TeclaExtendida = -258,
  Luces = -261,
  TamanoExtendido = -308,
  AgentePresente = -318,
  PortapapelesExtendido = 0xc0a1e5ce | 0,
}

const enum Portapapeles {
  Texto = 1,
  Capacidades = 1 << 24,
  Pide = 1 << 25,
  Pregunta = 1 << 26,
  Avisa = 1 << 27,
  Entrega = 1 << 28,
}

/** Lo que el lector necesita para seguir: tantos bytes juntos, o los renglones completos que haya. */
type Espera = number | { renglon: number; faltan: number };

export class ClienteRFB {
  ancho = 0;
  alto = 0;
  private readonly trozos: Uint8Array[] = [];
  private usado = 0;
  private disponibles = 0;
  private readonly lector: Generator<Espera, void, Uint8Array>;
  private espera: Espera = 0;
  private listo = false;
  private admiteTamano = false;
  private absoluto = false;
  private ultimo: { x: number; y: number } | null = null;
  /** El texto que la computadora ofrece a la cápsula. */
  private oferta = "";

  constructor(private readonly a: AvisosRFB) {
    this.lector = this.leer();
    this.espera = this.lector.next().value as Espera;
    a.enviar(Uint8Array.of(1));
  }

  // MARK: Lo que llega

  recibir(bytes: Uint8Array): void {
    this.trozos.push(bytes);
    this.disponibles += bytes.length;
    for (;;) {
      let pedazo: Uint8Array;
      if (typeof this.espera === "number") {
        if (this.disponibles < this.espera) return;
        pedazo = this.tomar(this.espera);
      } else {
        const { renglon, faltan } = this.espera;
        if (this.disponibles < renglon) return;
        // Todos los renglones que vengan enteros en el trozo actual pasan sin copiarse.
        const enteros = Math.min(faltan, Math.floor((this.trozos[0]!.length - this.usado) / renglon));
        pedazo = this.tomar(Math.max(1, enteros) * renglon);
      }
      const siguiente = this.lector.next(pedazo);
      if (siguiente.done) return;
      this.espera = siguiente.value;
    }
  }

  private tomar(n: number): Uint8Array {
    this.disponibles -= n;
    const primero = this.trozos[0]!;
    if (primero.length - this.usado >= n) {
      const parte = primero.subarray(this.usado, this.usado + n);
      this.usado += n;
      if (this.usado === primero.length) {
        this.trozos.shift();
        this.usado = 0;
      }
      return parte;
    }
    const junto = new Uint8Array(n);
    let lleno = 0;
    while (lleno < n) {
      const trozo = this.trozos[0]!;
      const parte = trozo.subarray(this.usado, this.usado + n - lleno);
      junto.set(parte, lleno);
      lleno += parte.length;
      this.usado += parte.length;
      if (this.usado === trozo.length) {
        this.trozos.shift();
        this.usado = 0;
      }
    }
    return junto;
  }

  private *leer(): Generator<Espera, void, Uint8Array> {
    const v = (b: Uint8Array) => new DataView(b.buffer, b.byteOffset, b.byteLength);
    const inicio = v(yield 24);
    this.ancho = inicio.getUint16(0);
    this.alto = inicio.getUint16(2);
    yield inicio.getUint32(20);
    this.a.tamano(this.ancho, this.alto);
    this.presentarse();
    this.listo = true;
    for (;;) {
      const tipo = (yield 1)[0];
      if (tipo === 0) {
        const tramos = v(yield 3).getUint16(1);
        // El siguiente cuadro se pide en cuanto empieza a llegar este: QEMU lo prepara mientras tanto.
        this.pedirCuadro(true);
        let pinto = false;
        for (let i = 0; i < tramos; i++) {
          const c = v(yield 12);
          const [x, y, ancho, alto, codigo] = [c.getUint16(0), c.getUint16(2), c.getUint16(4), c.getUint16(6), c.getInt32(8)];
          if (codigo === Codigo.UltimoTramo) break;
          pinto ||= codigo === Codigo.Crudo;
          yield* this.tramo(codigo, x, y, ancho, alto);
        }
        if (pinto) this.a.cuadro();
      } else if (tipo === 1) {
        yield v(yield 5).getUint16(3) * 6;
      } else if (tipo === 3) {
        const largo = v(yield 7).getInt32(3);
        const datos = yield Math.abs(largo);
        if (largo < 0) void this.leerPortapapeles(datos.slice());
      } else if (tipo !== 2) {
        throw new Error(`Mensaje de VNC desconocido: ${tipo}`);
      }
    }
  }

  private *tramo(codigo: number, x: number, y: number, ancho: number, alto: number): Generator<Espera, void, Uint8Array> {
    switch (codigo) {
      case Codigo.Crudo: {
        if (ancho === 0 || alto === 0) return;
        const renglon = ancho * 4;
        let hecho = 0;
        while (hecho < alto) {
          const pixeles = yield { renglon, faltan: alto - hecho };
          const n = pixeles.length / renglon;
          this.a.tramo(x, y + hecho, ancho, n, pixeles);
          hecho += n;
        }
        return;
      }
      case Codigo.TamanoExtendido: {
        const pantallas = (yield 4)[0]!;
        yield pantallas * 16;
        this.admiteTamano = true;
        // `y` distinto de cero es un aviso sobre el pedido, no un cambio.
        if (y === 0) this.cambiarTamano(ancho, alto);
        return;
      }
      case Codigo.Tamano:
        this.cambiarTamano(ancho, alto);
        return;
      case Codigo.CursorConAlfa: {
        yield 4;
        const pixeles = yield ancho * alto * 4;
        if (ancho && alto) this.a.cursor({ x, y, ancho, alto, pixeles: pixeles.slice() });
        return;
      }
      case Codigo.CursorSimple: {
        const color = (yield ancho * alto * 4).slice();
        const porRenglon = Math.floor((ancho + 7) / 8);
        const mascara = yield porRenglon * alto;
        for (let j = 0; j < alto; j++) {
          for (let i = 0; i < ancho; i++) {
            color[(j * ancho + i) * 4 + 3] = (mascara[j * porRenglon + (i >> 3)]! >> (7 - (i & 7))) & 1 ? 255 : 0;
          }
        }
        if (ancho && alto) this.a.cursor({ x, y, ancho, alto, pixeles: color });
        return;
      }
      case Codigo.TipoDePuntero:
        this.absoluto = x !== 0;
        this.a.puntero(this.absoluto);
        return;
      case Codigo.TeclaExtendida:
        return;
      case Codigo.Luces:
        this.a.luces((yield 1)[0]!);
        return;
      case Codigo.AgentePresente:
        this.a.agente((yield 1)[0] !== 0);
        return;
      default:
        throw new Error(`Tramo de VNC desconocido: ${codigo}`);
    }
  }

  private cambiarTamano(ancho: number, alto: number): void {
    if (ancho === this.ancho && alto === this.alto) return;
    this.ancho = ancho;
    this.alto = alto;
    this.a.tamano(ancho, alto);
    this.pedirCuadro(false);
  }

  // MARK: Lo que sale

  private mandar(largo: number, llenar: (v: DataView) => void): void {
    const bytes = new Uint8Array(largo);
    llenar(new DataView(bytes.buffer));
    this.a.enviar(bytes);
  }

  private presentarse(): void {
    // El mismo formato en que QEMU guarda la pantalla: así la copia tal cual, sin convertir cada píxel.
    this.mandar(20, (v) => {
      v.setUint8(4, 32);
      v.setUint8(5, 24);
      v.setUint8(7, 1);
      v.setUint16(8, 255);
      v.setUint16(10, 255);
      v.setUint16(12, 255);
      v.setUint8(14, 16);
      v.setUint8(15, 8);
    });
    const codigos = [Codigo.Crudo, Codigo.TamanoExtendido, Codigo.Tamano, Codigo.CursorConAlfa, Codigo.CursorSimple, Codigo.TipoDePuntero,
      Codigo.TeclaExtendida, Codigo.Luces, Codigo.PortapapelesExtendido, Codigo.AgentePresente];
    this.mandar(4 + codigos.length * 4, (v) => {
      v.setUint8(0, 2);
      v.setUint16(2, codigos.length);
      codigos.forEach((codigo, i) => v.setInt32(4 + i * 4, codigo));
    });
    this.pedirCuadro(false);
  }

  private pedirCuadro(incremental: boolean): void {
    this.mandar(10, (v) => {
      v.setUint8(0, 3);
      v.setUint8(1, incremental ? 1 : 0);
      v.setUint16(6, this.ancho);
      v.setUint16(8, this.alto);
    });
  }

  /** Vuelve a pedir la pantalla entera (por ejemplo, si se perdió el dibujo). */
  refrescar(): void {
    if (this.listo) this.pedirCuadro(false);
  }

  /** Una tecla por su código de teclado de PC; el sistema de la cápsula le aplica su propia distribución. */
  tecla(codigo: number, abajo: boolean): void {
    if (!this.listo) return;
    this.mandar(12, (v) => {
      v.setUint8(0, 255);
      v.setUint16(2, abajo ? 1 : 0);
      v.setUint32(8, codigo);
    });
  }

  puntero(x: number, y: number, botones: number): void {
    if (!this.listo) return;
    const aqui = { x: Math.max(0, Math.min(this.ancho - 1, x)), y: Math.max(0, Math.min(this.alto - 1, y)) };
    const antes = this.ultimo ?? aqui;
    this.ultimo = aqui;
    // Mientras la cápsula usa un ratón común, QEMU espera cuánto se movió, contado desde 0x7fff.
    const lugar = this.absoluto ? aqui : { x: 0x7fff + aqui.x - antes.x, y: 0x7fff + aqui.y - antes.y };
    this.mandar(6, (v) => {
      v.setUint8(0, 5);
      v.setUint8(1, botones);
      v.setUint16(2, lugar.x);
      v.setUint16(4, lugar.y);
    });
  }

  /** Pide otra resolución. QEMU se la pasa al sistema de la cápsula, que cambia si sabe hacerlo. */
  pedirTamano(ancho: number, alto: number): void {
    if (!this.listo || !this.admiteTamano) return;
    this.mandar(24, (v) => {
      v.setUint8(0, 251);
      v.setUint16(2, ancho);
      v.setUint16(4, alto);
      v.setUint8(6, 1);
      v.setUint16(16, ancho);
      v.setUint16(18, alto);
    });
  }

  // MARK: Portapapeles

  private mandarPortapapeles(acciones: number, datos: Uint8Array = new Uint8Array(0)): void {
    this.mandar(12 + datos.length, (v) => {
      v.setUint8(0, 6);
      v.setInt32(4, -(4 + datos.length));
      v.setUint32(8, acciones >>> 0);
      new Uint8Array(v.buffer).set(datos, 12);
    });
  }

  /** Ofrece a la cápsula el texto que se copió en la computadora. Se manda cuando alguien lo pegue. */
  ofrecer(texto: string): void {
    if (!this.listo) return;
    this.oferta = texto;
    this.mandarPortapapeles(Portapapeles.Avisa | (texto ? Portapapeles.Texto : 0));
  }

  private async leerPortapapeles(datos: Uint8Array): Promise<void> {
    if (datos.length < 4) return;
    const acciones = new DataView(datos.buffer).getUint32(0);
    if (acciones & Portapapeles.Capacidades) return;
    if (acciones & Portapapeles.Avisa) {
      if (acciones & Portapapeles.Texto) this.mandarPortapapeles(Portapapeles.Pide | Portapapeles.Texto);
    } else if (acciones & Portapapeles.Pide) {
      const texto = new TextEncoder().encode(this.oferta);
      const crudo = new Uint8Array(4 + texto.length);
      new DataView(crudo.buffer).setUint32(0, texto.length);
      crudo.set(texto, 4);
      this.mandarPortapapeles(Portapapeles.Entrega | Portapapeles.Texto, await pasarPor(new CompressionStream("deflate"), crudo));
    } else if (acciones & Portapapeles.Entrega && acciones & Portapapeles.Texto) {
      const crudo = await pasarPor(new DecompressionStream("deflate"), datos.subarray(4)).catch(() => null);
      if (!crudo || crudo.length < 4) return;
      const largo = new DataView(crudo.buffer).getUint32(0);
      const texto = new TextDecoder().decode(crudo.subarray(4, 4 + largo)).replace(/\0+$/, "");
      if (texto) this.a.portapapeles(texto);
    }
  }
}

async function pasarPor(filtro: CompressionStream | DecompressionStream, datos: Uint8Array): Promise<Uint8Array> {
  const flujo = new Blob([datos as Uint8Array<ArrayBuffer>]).stream().pipeThrough(filtro as unknown as ReadableWritablePair<Uint8Array, Uint8Array>);
  return new Uint8Array(await new Response(flujo).arrayBuffer());
}

// Lo que comparten el proceso principal y la interfaz.

export type Idioma = "es" | "en";
export type TemaID = "sala" | "nebulosa" | "codigo" | "steampunk" | "sakura" | "kintsugi" | "vaporwave";
export type Sistema = "linux" | "windows";
export type Plataforma = "linux" | "win32";

/** Todo lo que define a una cápsula. Se guarda como config.json dentro de su carpeta. */
export interface ConfigCapsula {
  id: string;
  nombre: string;
  sistema: Sistema;
  cpus: number;
  memoriaMB: number;
  discoGB: number;
  rutaISO: string | null;
  /** Arrancar primero de la ISO aunque el disco ya tenga un sistema (para reinstalar o reparar). */
  isoPrimero: boolean;
  /** Windows: el disco de controladores virtio-win, como un segundo CD. */
  rutaControladores: string | null;
  rutaCompartida: string | null;
  compartidaSoloLectura: boolean;
  anchoPantalla: number;
  altoPantalla: number;
  /** La resolución del sistema de la cápsula sigue el tamaño de la ventana. */
  pantallaAdaptable: boolean;
  audio: boolean;
  microfono: boolean;
  portapapeles: boolean;
  esclusa: boolean;
  /** A pantalla completa, las teclas del sistema (Alt+Tab, la tecla Windows…) van a la cápsula. */
  atajosDelSistema: boolean;
  /** Aceleración 3D con VirGL (solo cuando la computadora corre Linux). */
  aceleracion3D: boolean;
  direccionMAC: string;
  creada: string;
}

/** Copia del disco de una cápsula apagada, a la que se puede volver. */
export interface Instantanea {
  id: string;
  nombre: string;
  fecha: string;
}

export type EstadoMision = "tierra" | "arrancando" | "restaurando" | "orbita" | "pausa" | "apagando" | "suspendiendo";

/** Estados en los que el motor de la cápsula está encendido. */
export const ACTIVOS: readonly EstadoMision[] = ["arrancando", "restaurando", "orbita", "pausa", "apagando", "suspendiendo"];

export type Presion = "normal" | "aviso" | "critica";

/** Un archivo o carpeta de la esclusa. */
export interface Carga {
  nombre: string;
  bytes: number;
  esCarpeta: boolean;
  fecha: number;
  /** Se está copiando todavía. */
  llegando: boolean;
}

export interface EstadoEsclusa {
  cargas: Carga[];
  enviando: number;
  falla: string | null;
  aviso: string | null;
}

export interface Capsula {
  config: ConfigCapsula;
  estado: EstadoMision;
  /** Cuándo llegó a órbita (milisegundos desde 1970). */
  inicio: number | null;
  /** Cuándo se pulsó Lanzar, para la cuenta regresiva. */
  lanzamiento: number | null;
  aviso: string | null;
  suspendida: boolean;
  /** Vive en un disco que ahora no está conectado. */
  desconectada: boolean;
  externa: boolean;
  /** El nombre del disco o la carpeta donde vive, si no es la de la app. */
  lugar: string;
  ruta: string;
  /** Lo que ocupa hoy su disco virtual. */
  usoDisco: number;
  objetivoMB: number;
  minimoMB: number;
  /** Lo que el sistema de la cápsula dice que usa (si su controlador de globo ya responde). */
  usadaMB: number | null;
  valvulaAutomatica: boolean;
  presion: Presion;
  instantaneas: Instantanea[];
  esclusa: EstadoEsclusa;
  /** La dirección que se abre dentro de la cápsula para la esclusa y la carpeta compartida. */
  direccionCarpetas: string | null;
  /** A dónde puede mandar la cápsula lo que copia, si su agente no lo hace. */
  direccionPortapapeles: string | null;
  /** Por qué no se puede suspender ahora, o null si se puede. */
  sinSuspender: string | null;
  /** Corre con el procesador emulado: lento. */
  emulada: boolean;
  /** La ISO que está puesta en el lector de una cápsula en órbita. */
  isoPuesta: string | null;
}

export interface Ajustes {
  idioma: Idioma;
  tema: TemaID;
  /** 1 = paneles opacos; valores menores dejan ver el fondo. */
  opacidadPaneles: number;
  fondoAnimado: boolean;
  sonidos: boolean;
  actualizarSola: boolean;
}

/** Cómo corre las cápsulas esta computadora. */
export type Aceleracion =
  | { tipo: "revisando" }
  | { tipo: "lista"; motor: string }
  /** Sin aceleración: las cápsulas arrancan con el procesador emulado. */
  | { tipo: "falta"; causa: "sinPermiso" | "apagada" | "sinFuncion" | "reiniciar" | "desconocida"; detalle: string };

export interface Equipo {
  hilos: number;
  nucleos: number;
  memoriaMB: number;
  cpuMaximo: number;
  memoriaMaximaMB: number;
  nombre: string;
}

export interface ManifiestoLinux {
  nombre: string;
  version: string;
  arquitectura: string;
  archivo: string;
  tamano: number;
  sha256: string;
  partes: { archivo: string; tamano: number; sha256: string }[];
}

/** La descarga de Andromeda Linux. */
export interface EstadoLinux {
  fase: "sinRevisar" | "buscando" | "listo" | "descargando" | "revisando" | "falla";
  mensaje: string | null;
  version: string | null;
  tamano: number;
  partes: number;
  parte: number;
  hecho: number;
  porSegundo: number;
  /** La ISO más nueva que ya está en esta computadora, revisada. */
  isoLocal: string | null;
  versionLocal: string | null;
  hayNueva: boolean;
}

export interface EstadoActualizacion {
  fase: "quieto" | "buscando" | "alDia" | "disponible" | "descargando" | "lista" | "falla";
  version: string | null;
  porcentaje: number;
  mensaje: string | null;
  /** Se instala sola al cerrar la app. */
  alCerrar: boolean;
}

export interface Estado {
  version: string;
  plataforma: Plataforma;
  /** Es una prueba automática: sin sonidos ni consultas a la red. */
  prueba: boolean;
  ajustes: Ajustes;
  arranqueSeguro: boolean;
  capsulas: Capsula[];
  equipo: Equipo;
  aceleracion: Aceleracion;
  linux: EstadoLinux;
  actualizacion: EstadoActualizacion;
  /** Lo que la app está haciendo con archivos grandes (copiar, importar…). */
  trabajando: string | null;
}

/** Cómo quedaría una cápsula nueva guardada en una carpeta. */
export interface RevisionDestino {
  nombre: string;
  libres: number | null;
  avisos: string[];
  error: string | null;
}

/** Las acciones que la interfaz puede pedir al proceso principal. */
export interface Acciones {
  estado(): Estado;
  fijarAjustes(cambios: Partial<Ajustes>): void;
  quitarArranqueSeguro(): void;

  borrador(sistema: Sistema): ConfigCapsula;
  crear(config: ConfigCapsula, destino: string | null): string | null;
  actualizar(config: ConfigCapsula): boolean;
  eliminar(id: string): void;
  duplicar(id: string): string | null;
  exportar(id: string): void;
  importar(): string | null;
  mostrar(id: string): void;
  buscarDiscos(): void;
  revisarDestino(carpeta: string | null, discoGB: number): RevisionDestino;

  tomarInstantanea(id: string, nombre: string): void;
  restaurarInstantanea(id: string, instantanea: string): void;
  borrarInstantanea(id: string, instantanea: string): void;

  lanzar(id: string): void;
  pausar(id: string): void;
  reanudar(id: string): void;
  apagar(id: string): void;
  suspender(id: string): void;
  abortar(id: string): void;
  descartarEstado(id: string): void;
  fijarGlobo(id: string, mb: number): void;
  valvula(id: string, automatica: boolean): void;
  /** Pone una ISO en el lector de una cápsula en órbita, o lo vacía. */
  cambiarISO(id: string, ruta: string | null): void;
  olvidarAviso(id: string): void;
  mostrarRegistro(id: string): void;

  enviarArchivos(id: string, rutas: string[]): void;
  abrirEsclusa(id: string): void;
  vaciarEsclusa(id: string): void;
  mostrarCarga(id: string, nombre: string): void;
  olvidarEsclusa(id: string): void;

  elegirISO(): string | null;
  elegirArchivos(): string[];
  elegirCarpeta(): string | null;
  elegirDestino(): string | null;
  abrirEnlace(url: string): void;
  copiar(texto: string): void;
  leerPortapapeles(): string;

  revisarAceleracion(): void;
  activarHipervisor(): void;
  reiniciarComputadora(): void;

  revisarLinux(): void;
  descargarLinux(capsula: string | null): void;
  cancelarLinux(): void;

  buscarActualizacion(): void;
  descargarActualizacion(): void;
  instalarActualizacion(): void;
}

export type Accion = keyof Acciones;

/** Lo que la precarga deja a la vista de la interfaz como `window.andromeda`. */
export interface Puente {
  pedir<A extends Accion>(accion: A, ...datos: Parameters<Acciones[A]>): Promise<ReturnType<Acciones[A]>>;
  alCambiar(avisar: (estado: Estado) => void): void;
  /** Un error que la persona tiene que ver. */
  alFallar(avisar: (mensaje: string) => void): void;
  alSonar(avisar: (sonido: string) => void): void;
  /** Pide la pantalla de una cápsula: llega como un mensaje de la ventana con su puerto. */
  pedirPantalla(id: string, clave: number): void;
  arrastrarCarga(id: string, nombre: string): void;
  rutaDe(archivo: File): string;
  colorVentana(fondo: string, simbolos: string, oscuro: boolean): void;
}

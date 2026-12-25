import { useState } from "preact/hooks";
import * as formato from "../../comun/formato.ts";
import type { Capsula } from "../../comun/tipos.ts";
import { Compuerta } from "../componentes/Compuerta.tsx";
import { Boton, Rotulo } from "../componentes/Instrumentos.tsx";
import { estaActiva, fecha, pedir, preguntar, t, useEstado } from "../estado.ts";

/** Manda a la esclusa los archivos que se soltaron. */
export function soltar(evento: DragEvent, id: string): void {
  evento.preventDefault();
  const rutas = [...(evento.dataTransfer?.files ?? [])].map((x) => window.andromeda.rutaDe(x)).filter(Boolean);
  if (rutas.length > 0) void pedir("enviarArchivos", id, rutas);
}

export const traeArchivos = (evento: DragEvent): boolean => evento.dataTransfer?.types.includes("Files") ?? false;

/** La bandeja de la esclusa de carga: recibe lo que sueltas y muestra lo que llega de la cápsula. */
export function ContenidoEsclusa({ capsula: c, conTitulo }: { capsula: Capsula; conTitulo: boolean }) {
  useEstado();
  const [encima, setEncima] = useState(false);
  const { cargas, enviando, falla, aviso } = c.esclusa;
  const id = c.config.id;
  const activa = estaActiva(c);
  const vaciar = async () => {
    if (await preguntar(t("¿Vaciar la esclusa?", "Empty the airlock?"),
      t("Lo que hay en la esclusa se va a la papelera de tu computadora y deja de verse en la cápsula.", "Everything in the airlock goes to your computer's trash and disappears from the capsule."),
      t("Mandar todo a la papelera", "Move everything to the trash"))) void pedir("vaciarEsclusa", id);
  };
  const elegir = async () => {
    const rutas = await pedir("elegirArchivos");
    if (rutas?.length) void pedir("enviarArchivos", id, rutas);
  };
  return (
    <div class={`esclusa ${encima ? "encima" : ""}`}
      onDragOver={(e) => {
        if (!traeArchivos(e)) return;
        e.preventDefault();
        setEncima(true);
      }}
      onDragLeave={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget as Node | null)) setEncima(false);
      }}
      onDrop={(e) => {
        setEncima(false);
        soltar(e, id);
      }}>
      <div class="fila arriba">
        <Compuerta abierta={encima || enviando > 0} tamano={46} />
        <div>
          {conTitulo && <Rotulo>{t("Esclusa de carga", "Cargo airlock")}</Rotulo>}
          <p>{enviando > 0
            ? t("Copiando a la esclusa…", "Copying to the airlock…")
            : cargas.length > 0
              ? t("Arrastra de aquí a tu escritorio lo que quieras sacar.", "Drag whatever you want out from here to your desktop.")
              : activa
                ? t("Suelta archivos aquí o sobre la pantalla para mandarlos a la cápsula.", "Drop files here or on the screen to send them to the capsule.")
                : t("Suelta archivos aquí: la cápsula los encontrará cuando despegue.", "Drop files here: the capsule will find them when it launches.")}</p>
          <button type="button" class="enlace" onClick={() => void elegir()}>{t("Elegir archivos…", "Choose files…")}</button>
        </div>
      </div>
      {falla && (
        <p class="mensaje malo" role="alert">{falla}{" "}
          <button type="button" class="enlace" onClick={() => void pedir("olvidarEsclusa", id)}>{t("Ocultar", "Hide")}</button>
        </p>
      )}
      {aviso && <p class="mensaje bueno" role="status">{aviso}</p>}
      {cargas.length > 0 && (
        <ul class="cargas">
          {cargas.map((carga) => (
            <li key={carga.nombre} draggable title={t("Arrástralo a tu escritorio o a otra ventana.", "Drag it to your desktop or another window.")}
              onDragStart={(e) => {
                e.preventDefault();
                window.andromeda.arrastrarCarga(id, carga.nombre);
              }}>
              <i class={carga.esCarpeta ? "carpeta" : "hoja-papel"} aria-hidden="true" />
              <span class="dos-lineas"><b>{carga.nombre}</b><small>{carga.llegando
                ? t("Llegando…", "Arriving…")
                : `${carga.esCarpeta ? t("Carpeta", "Folder") : formato.bytes(carga.bytes)} · ${fecha(carga.fecha)}`}</small></span>
              <button type="button" class="enlace" onClick={() => void pedir("mostrarCarga", id, carga.nombre)}>{t("Mostrar", "Show")}</button>
            </li>
          ))}
        </ul>
      )}
      <div class="fila">
        <Boton expandir alPulsar={() => void pedir("abrirEsclusa", id)}>{t("Abrir", "Open")}</Boton>
        <Boton expandir desactivado={cargas.length === 0} alPulsar={() => void vaciar()}>{t("Vaciar", "Empty")}</Boton>
      </div>
    </div>
  );
}

/** La dirección que se abre dentro de la cápsula para ver la esclusa y la carpeta compartida. */
export function DireccionCarpetas({ direccion }: { direccion: string | null }) {
  useEstado();
  const [copiada, setCopiada] = useState(false);
  if (!direccion) return null;
  return (
    <div class="direccion">
      <p>{t("Dentro de la cápsula, abre esta dirección en su navegador:", "Inside the capsule, open this address in its browser:")}</p>
      <div class="fila entre">
        <code>{direccion}</code>
        <Boton alPulsar={() => {
          void pedir("copiar", direccion);
          setCopiada(true);
        }}>{copiada ? t("Copiada", "Copied") : t("Copiar", "Copy")}</Boton>
      </div>
    </div>
  );
}

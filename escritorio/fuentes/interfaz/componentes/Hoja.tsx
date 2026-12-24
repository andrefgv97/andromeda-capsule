import type { ComponentChildren } from "preact";
import { useEffect, useRef } from "preact/hooks";
import { fijar, local, t, useEstado } from "../estado.ts";
import { Boton } from "./Instrumentos.tsx";

/** Una hoja sobre la sala de control. Esc la cierra; el foco se queda dentro y al cerrar regresa a donde estaba. */
export function Hoja(p: { children: ComponentChildren; clase?: string; etiqueta: string; alCerrar: () => void }) {
  const dialogo = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const d = dialogo.current!;
    d.showModal();
    return () => d.close();
  }, []);
  return (
    <dialog ref={dialogo} class={`hoja ${p.clase ?? ""}`} aria-label={p.etiqueta} onCancel={(e) => {
      e.preventDefault();
      p.alCerrar();
    }}>
      {p.children}
    </dialog>
  );
}

/** Las preguntas («¿Volver a esta instantánea?») y las fallas que la persona tiene que ver. */
export function Avisos() {
  useEstado();
  const { pregunta, falla } = local;
  if (falla !== null) {
    const cerrar = () => fijar({ falla: null });
    return (
      <Hoja clase="aviso" etiqueta={t("Algo salió mal", "Something went wrong")} alCerrar={cerrar}>
        <h2 class="titulo">{t("Algo salió mal", "Something went wrong")}</h2>
        <p class="detalle-falla">{falla}</p>
        <div class="fila fin"><Boton tono="principal" alPulsar={cerrar}>{t("Entendido", "Got it")}</Boton></div>
      </Hoja>
    );
  }
  if (!pregunta) return null;
  const responder = (si: boolean) => {
    fijar({ pregunta: null });
    pregunta.responder(si);
  };
  return (
    <Hoja clase="aviso" etiqueta={pregunta.titulo} alCerrar={() => responder(false)}>
      <h2 class="titulo">{pregunta.titulo}</h2>
      <p>{pregunta.mensaje}</p>
      <div class="fila fin">
        <Boton alPulsar={() => responder(false)}>{t("Cancelar", "Cancel")}</Boton>
        <Boton tono={pregunta.peligro ? "peligro" : "principal"} alPulsar={() => responder(true)}>{pregunta.boton}</Boton>
      </div>
    </Hoja>
  );
}

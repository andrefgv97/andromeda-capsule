import { render } from "preact";
import { useEffect } from "preact/hooks";
import { Avisos } from "./componentes/Hoja.tsx";
import { arrancarEstado, estado, estaActiva, fijar, local, t, useEstado } from "./estado.ts";
import "./estilo.css";
import { Fondo } from "./fondos/Fondo.tsx";
import "./letras.css";
import { sonar } from "./sonidos.ts";
import { aplicarTema } from "./temas.ts";
import { prepararGrano } from "./textura.ts";
import { BarraLateral } from "./vistas/BarraLateral.tsx";
import { Formulario } from "./vistas/Formulario.tsx";
import { Manual } from "./vistas/Manual.tsx";
import { VistaCapsula } from "./vistas/VistaCapsula.tsx";
import { VistaVacia } from "./vistas/VistaVacia.tsx";

/** La sala de control: fondo mural, consola lateral con las misiones y la cápsula elegida. */
function SalaDeControl() {
  const e = useEstado();
  const { ajustes } = e;
  const elegida = e.capsulas.find((c) => c.config.id === local.seleccion) ?? null;
  useEffect(() => aplicarTema(ajustes.tema, ajustes.opacidadPaneles), [ajustes.tema, ajustes.opacidadPaneles]);
  useEffect(() => {
    document.documentElement.lang = ajustes.idioma;
  }, [ajustes.idioma]);
  useEffect(() => {
    const atajo = (k: KeyboardEvent) => {
      if (k.ctrlKey && !k.shiftKey && !k.altKey && k.key.toLowerCase() === "n" && !local.hoja) {
        k.preventDefault();
        fijar({ hoja: { tipo: "nueva" } });
      }
    };
    addEventListener("keydown", atajo);
    // Un archivo soltado fuera de lugar no debe abrirse en la ventana.
    const nada = (d: DragEvent) => d.preventDefault();
    addEventListener("dragover", nada);
    addEventListener("drop", nada);
    return () => {
      removeEventListener("keydown", atajo);
      removeEventListener("dragover", nada);
      removeEventListener("drop", nada);
    };
  }, []);
  const { hoja } = local;
  const enEdicion = hoja?.tipo === "editar" ? e.capsulas.find((c) => c.config.id === hoja.id) : undefined;
  // Con la pantalla de una cápsula a la vista, el fondo se queda quieto para no gastar procesador.
  const enReposo = elegida !== null && estaActiva(elegida);
  return (
    <>
      {e.arranqueSeguro ? <div class="fondo" /> : <Fondo tema={ajustes.tema} animado={ajustes.fondoAnimado && !enReposo} />}
      <div class="barra-titulo"><span>Andromeda Capsule</span></div>
      <div class="sala">
        <BarraLateral />
        {elegida ? <VistaCapsula key={elegida.config.id} capsula={elegida} /> : <main class="consola"><VistaVacia /></main>}
      </div>
      {e.trabajando && <div class="trabajando" role="status"><i class="giro" aria-hidden="true" />{e.trabajando}</div>}
      {hoja?.tipo === "nueva" && <Formulario original={null} />}
      {enEdicion && <Formulario key={enEdicion.config.id} original={enEdicion} />}
      {hoja?.tipo === "manual" && <Manual />}
      <Avisos />
    </>
  );
}

await arrancarEstado();
prepararGrano();
aplicarTema(estado.ajustes.tema, estado.ajustes.opacidadPaneles);
window.andromeda.alSonar(sonar);
document.title = `Andromeda Capsule · ${t("Sala de control", "Control room")}`;
render(<SalaDeControl />, document.getElementById("app")!);

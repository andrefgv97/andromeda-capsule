import { Boton, Panel, Rotulo } from "../componentes/Instrumentos.tsx";
import { Parche } from "../componentes/Parche.tsx";
import { fijar, t, useEstado } from "../estado.ts";

/** Plataforma vacía: el parche de la misión espera a la primera cápsula. */
export function VistaVacia() {
  useEstado();
  return (
    <Panel clase="vacia">
      <Parche nombre="Andromeda" tamano={220} />
      <div>
        <Rotulo>{t("Plataforma libre", "Pad is clear")}</Rotulo>
        <h1 class="titulo grande">{t("Prepara tu primera cápsula", "Prepare your first capsule")}</h1>
        <p>{t("Cada cápsula es un Linux completo que corre dentro de tu computadora, con su propio disco y su propia pantalla. Para empezar necesitas la imagen ISO del sistema que quieras instalar, o la app te descarga Andromeda Linux.",
          "Each capsule is a full Linux running inside your computer, with its own disk and its own screen. To start you need the ISO image of the system you want to install, or the app downloads Andromeda Linux for you.")}</p>
        <div class="fila">
          <Boton tono="principal" alPulsar={() => fijar({ hoja: { tipo: "nueva" } })}>{t("Nueva cápsula", "New capsule")}</Boton>
          <Boton alPulsar={() => fijar({ hoja: { tipo: "manual" } })}>{t("Primeros pasos", "Getting started")}</Boton>
        </div>
      </div>
    </Panel>
  );
}

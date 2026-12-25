import type { Capsula, Instantanea } from "../../comun/tipos.ts";
import { Boton, Panel, Rotulo } from "../componentes/Instrumentos.tsx";
import { fecha, fijar, pedir, preguntar, t, useEstado } from "../estado.ts";

/** En tierra: las instantáneas y el hangar. */
export function ColumnaTierra({ capsula: c }: { capsula: Capsula }) {
  const { trabajando, plataforma } = useEstado();
  const id = c.config.id;
  const ocupada = trabajando !== null;
  const duplicar = async () => {
    const nueva = await pedir("duplicar", id);
    if (nueva) fijar({ seleccion: nueva });
  };
  const eliminar = async () => {
    if (await preguntar(t(`¿Mandar «${c.config.nombre}» a la papelera?`, `Move “${c.config.nombre}” to the trash?`),
      t("Se va con su disco y sus instantáneas. Mientras no vacíes la papelera, la puedes recuperar.", "It goes with its disk and snapshots. Until you empty the trash, you can get it back."),
      t("Mandar a la papelera", "Move to trash"))) void pedir("eliminar", id);
  };
  return (
    <div class="columna">
      <Panel>
        <Rotulo>{t("Instantáneas", "Snapshots")}</Rotulo>
        {c.instantaneas.length === 0
          ? <p>{t("Toma una antes de experimentar: si algo se rompe, vuelves a ella en segundos.", "Take one before experimenting: if something breaks, you can go back to it in seconds.")}</p>
          : <ul class="instantaneas">{c.instantaneas.map((x) => <FilaInstantanea key={x.id} capsula={id} foto={x} ocupada={ocupada} />)}</ul>}
        <Boton expandir desactivado={ocupada || c.suspendida} alPulsar={() => void pedir("tomarInstantanea", id, `${t("Instantánea del", "Snapshot of")} ${fecha(Date.now())}`)}
          ayuda={c.suspendida
            ? t("Descarta o continúa la misión suspendida antes de tomar una instantánea.", "Discard or continue the suspended mission before taking a snapshot.")
            : t("Guarda el disco tal como está ahora.", "Saves the disk as it is right now.")}>
          {t("Tomar instantánea", "Take snapshot")}
        </Boton>
      </Panel>
      <Panel>
        <Rotulo>Hangar</Rotulo>
        <p class="recortada" title={c.ruta}>{c.externa ? t(`En «${c.lugar}»`, `On “${c.lugar}”`) : t("En esta computadora", "On this computer")}</p>
        <Boton expandir desactivado={ocupada} alPulsar={() => fijar({ hoja: { tipo: "editar", id } })}>{t("Editar ajustes", "Edit settings")}</Boton>
        <Boton expandir desactivado={ocupada || c.suspendida} alPulsar={() => void duplicar()}
          ayuda={t("Hace otra cápsula igual, con su disco tal como está ahora, junto a la original.", "Makes another identical capsule, with its disk as it is now, next to the original.")}>{t("Duplicar", "Duplicate")}</Boton>
        <Boton expandir desactivado={ocupada} alPulsar={() => void pedir("exportar", id)}>{t("Exportar copia…", "Export a copy…")}</Boton>
        <Boton expandir alPulsar={() => void pedir("mostrar", id)}>{plataforma === "win32" ? t("Mostrar en el Explorador", "Show in Explorer") : t("Mostrar en su carpeta", "Show in its folder")}</Boton>
        <Boton tono="peligro" expandir desactivado={ocupada} alPulsar={() => void eliminar()}>{t("Mandar a la papelera", "Move to trash")}</Boton>
      </Panel>
    </div>
  );
}

function FilaInstantanea({ capsula, foto, ocupada }: { capsula: string; foto: Instantanea; ocupada: boolean }) {
  const volver = async () => {
    if (await preguntar(t("¿Volver a esta instantánea?", "Restore this snapshot?"),
      t("El disco de la cápsula regresa a como estaba en ese momento. Lo que hiciste después se pierde.", "The capsule's disk goes back to how it was at that moment. Anything you did afterwards is lost."),
      t("Volver", "Restore"))) void pedir("restaurarInstantanea", capsula, foto.id);
  };
  const borrar = async () => {
    if (await preguntar(t("¿Borrar esta instantánea?", "Delete this snapshot?"), foto.nombre, t("Borrar", "Delete"))) void pedir("borrarInstantanea", capsula, foto.id);
  };
  return (
    <li>
      <span class="dos-lineas"><b>{foto.nombre}</b><small>{fecha(foto.fecha)}</small></span>
      <Boton desactivado={ocupada} alPulsar={() => void volver()}>{t("Volver", "Restore")}</Boton>
      <button type="button" class="enlace malo" disabled={ocupada} onClick={() => void borrar()}>{t("Borrar", "Delete")}</button>
    </li>
  );
}

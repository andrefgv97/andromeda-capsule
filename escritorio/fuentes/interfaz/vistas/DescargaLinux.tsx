import { useEffect } from "preact/hooks";
import * as formato from "../../comun/formato.ts";
import { Boton } from "../componentes/Instrumentos.tsx";
import { Parche } from "../componentes/Parche.tsx";
import { pedir, t, useEstado } from "../estado.ts";

/** Andromeda Linux en la lista de prevuelo y en el formulario: buscar la última versión, descargarla y usarla. */
export function DescargaLinux(p: { capsula: string | null; destacado?: boolean; alUsar: (iso: string) => void }) {
  const { linux: l } = useEstado();
  useEffect(() => void pedir("revisarLinux"), []);
  const tono = p.destacado === false ? "normal" : "principal";
  const porcentaje = l.tamano > 0 ? Math.floor((l.hecho / l.tamano) * 100) : 0;
  const falta = l.porSegundo > 1e5 ? Math.ceil((l.tamano - l.hecho) / l.porSegundo / 60) : null;
  return (
    <div class="andromeda-linux">
      <div class="fila">
        <Parche nombre="Andromeda Linux" tamano={32} />
        <p class="dos-lineas"><b>Andromeda Linux</b><small>{t("La distro de Andromeda Phantom, para x86_64", "Andromeda Phantom's distro, for x86_64")}</small></p>
      </div>
      {l.fase === "descargando" || l.fase === "revisando" ? (
        <>
          <progress max={Math.max(1, l.tamano)} value={l.hecho} aria-label={t("Descarga de Andromeda Linux", "Andromeda Linux download")} />
          <div class="fila entre">
            <span class="cifras">
              {l.fase === "revisando"
                ? t("Revisando la ISO…", "Checking the ISO…")
                : `${porcentaje} % · ${formato.bytes(l.hecho)} ${t("de", "of")} ${formato.bytes(l.tamano)}`
                  + (l.porSegundo > 0 ? ` · ${formato.bytes(l.porSegundo)}/s` : "")
                  + (falta !== null ? ` · ${falta > 90 ? `${Math.round(falta / 60)} h` : `${falta} min`}` : "")}
            </span>
            <Boton alPulsar={() => void pedir("cancelarLinux")}>{t("Cancelar", "Cancel")}</Boton>
          </div>
        </>
      ) : (
        <>
          {l.isoLocal && (
            <>
              <p>{t(`La versión ${l.versionLocal} ya está en esta computadora, revisada.`, `Version ${l.versionLocal} is already on this computer, checked.`)}</p>
              <Boton tono={tono} alPulsar={() => p.alUsar(l.isoLocal!)}>{t(`Usar Andromeda Linux ${l.versionLocal}`, `Use Andromeda Linux ${l.versionLocal}`)}</Boton>
            </>
          )}
          {l.hayNueva && l.version && (
            <>
              <p>{l.isoLocal
                ? t(`Hay una versión nueva: ${l.version} (${formato.bytes(l.tamano)}).`, `There's a new version: ${l.version} (${formato.bytes(l.tamano)}).`)
                : t(`Versión ${l.version} · ${formato.bytes(l.tamano)}. Se descarga de GitHub, se revisa y se conecta sola a esta cápsula. Si se corta, sigue donde se quedó.`,
                    `Version ${l.version} · ${formato.bytes(l.tamano)}. It downloads from GitHub, gets checked and attaches itself to this capsule. If it's cut off, it continues where it stopped.`)}</p>
              <Boton tono={l.isoLocal ? "normal" : tono} alPulsar={() => void pedir("descargarLinux", p.capsula)}>
                {t(`Descargar Andromeda Linux ${l.version}`, `Download Andromeda Linux ${l.version}`)}
              </Boton>
            </>
          )}
          {l.fase === "buscando" && !l.isoLocal && <p>{t("Buscando la última versión…", "Looking for the latest version…")}</p>}
          {l.fase === "falla" && (
            <>
              <p class="malo">{l.mensaje}</p>
              <Boton alPulsar={() => void pedir(l.version ? "descargarLinux" : "revisarLinux", ...((l.version ? [p.capsula] : []) as never))}>{t("Intentar otra vez", "Try again")}</Boton>
            </>
          )}
        </>
      )}
    </div>
  );
}

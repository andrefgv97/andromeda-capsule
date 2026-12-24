import type { ComponentChildren } from "preact";
import * as formato from "../../comun/formato.ts";
import type { Capsula, ConfigCapsula } from "../../comun/tipos.ts";
import { Anunciador, Boton, Lectura, Palanca, Panel, Rotulo } from "../componentes/Instrumentos.tsx";
import { pedir, t, useEstado } from "../estado.ts";
import { DescargaLinux } from "./DescargaLinux.tsx";
import { ContenidoEsclusa } from "./PanelEsclusa.tsx";

const WINDOWS_ISO = "https://www.microsoft.com/software-download/windows11";
const VIRTIO_WIN = "https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/";
/** Un disco virtual recién creado ocupa menos que esto; uno que pasa de lo segundo ya tiene un sistema instalado. */
const VACIO = 1024 ** 2;
const CON_SISTEMA = 300 * 1024 ** 2;
const nombreDe = (ruta: string) => ruta.split(/[\\/]/).pop() ?? ruta;

/** Lista de prevuelo: todo lo que la cápsula lleva puesto antes de despegar. */
export function ListaPrevuelo({ capsula: c }: { capsula: Capsula }) {
  useEstado();
  const { config } = c;
  const windows = config.sistema === "windows";
  const cambiar = (cambios: Partial<ConfigCapsula>) => void pedir("actualizar", { ...config, ...cambios });
  const elegirISO = async () => {
    const rutaISO = await pedir("elegirISO");
    if (rutaISO) cambiar({ rutaISO });
  };
  const elegirCarpeta = async () => {
    const rutaCompartida = await pedir("elegirCarpeta");
    if (rutaCompartida) cambiar({ rutaCompartida });
  };
  const elegirControladores = async () => {
    const rutaControladores = await pedir("elegirISO");
    if (rutaControladores) cambiar({ rutaControladores });
  };
  return (
    <Panel clase="prevuelo">
      <Rotulo>{t("Lista de prevuelo", "Pre-flight checklist")}</Rotulo>
      <div class="recorrido">
        {c.suspendida && <TarjetaSuspendida id={config.id} />}
        <Seccion titulo={t("Medio de instalación", "Installation media")} listo={config.rutaISO !== null}>
          {config.rutaISO ? (
            <>
              <p class="dos-lineas"><b>{nombreDe(config.rutaISO)}</b><small class="recortada" title={config.rutaISO}>{config.rutaISO}</small></p>
              <p>{t("La cápsula arranca de la ISO mientras su disco esté vacío. Con el sistema instalado, arranca del disco.",
                "The capsule boots from the ISO while its disk is empty. Once the system is installed, it boots from the disk.")}</p>
              <Palanca encendida={config.isoPrimero} alCambiar={(isoPrimero) => cambiar({ isoPrimero })}>
                {t("Arrancar siempre de la ISO (para reinstalar o reparar)", "Always boot from the ISO (to reinstall or repair)")}
              </Palanca>
              <div class="fila">
                <Boton alPulsar={() => void elegirISO()}>{t("Cambiar ISO…", "Change ISO…")}</Boton>
                <Boton alPulsar={() => cambiar({ rutaISO: null, isoPrimero: false })}>{t("Quitar ISO", "Remove ISO")}</Boton>
              </div>
            </>
          ) : (
            <>
              <p>{c.usoDisco < VACIO
                ? t("El disco está vacío: conecta la ISO del sistema que quieras instalar.", "The disk is empty: attach the ISO of the system you want to install.")
                : t("Sin ISO: la cápsula arranca desde su propio disco.", "No ISO: the capsule boots from its own disk.")}</p>
              {windows
                ? <p>{t("Para instalar Windows 11, descarga de Microsoft la imagen de disco (ISO) para dispositivos x64 y conéctala aquí.", "To install Windows 11, download the disk image (ISO) for x64 devices from Microsoft and attach it here.")}{" "}
                    <Enlace url={WINDOWS_ISO}>{t("Abrir la página de descarga de Microsoft", "Open Microsoft's download page")}</Enlace></p>
                : <DescargaLinux capsula={config.id} destacado={c.usoDisco < CON_SISTEMA} alUsar={(rutaISO) => cambiar({ rutaISO })} />}
              <div class="fila"><Boton alPulsar={() => void elegirISO()}>{windows ? t("Conectar ISO…", "Attach ISO…") : t("Conectar otra ISO…", "Attach another ISO…")}</Boton></div>
            </>
          )}
        </Seccion>
        {windows && (
          <Seccion titulo={t("Controladores (virtio-win)", "Drivers (virtio-win)")} listo={config.rutaControladores !== null}>
            <p>{config.rutaControladores
              ? nombreDe(config.rutaControladores)
              : t("Con ellos, Windows cambia de resolución y comparte el portapapeles. Descarga virtio-win.iso y conéctalo como segundo CD; dentro de Windows, ejecuta virtio-win-guest-tools.",
                  "With them, Windows changes resolution and shares the clipboard. Download virtio-win.iso and attach it as a second CD; inside Windows, run virtio-win-guest-tools.")}{" "}
              {!config.rutaControladores && <Enlace url={VIRTIO_WIN}>{t("Abrir la página de Fedora", "Open Fedora's page")}</Enlace>}</p>
            <div class="fila">
              <Boton alPulsar={() => void elegirControladores()}>{config.rutaControladores ? t("Cambiar…", "Change…") : t("Conectar virtio-win…", "Attach virtio-win…")}</Boton>
              {config.rutaControladores && <Boton alPulsar={() => cambiar({ rutaControladores: null })}>{t("Quitar", "Remove")}</Boton>}
            </div>
          </Seccion>
        )}
        <Seccion titulo={t("Carpeta compartida", "Shared folder")} listo={config.rutaCompartida !== null}>
          {config.rutaCompartida ? (
            <>
              <p class="recortada" title={config.rutaCompartida}>{config.rutaCompartida}</p>
              <Palanca encendida={config.compartidaSoloLectura} alCambiar={(compartidaSoloLectura) => cambiar({ compartidaSoloLectura })}>{t("Solo lectura para la cápsula", "Read-only for the capsule")}</Palanca>
              <AvisoCarpetaAmplia ruta={config.rutaCompartida} soloLectura={config.compartidaSoloLectura} />
              <div class="fila">
                <Boton alPulsar={() => void elegirCarpeta()}>{t("Cambiar carpeta…", "Change folder…")}</Boton>
                <Boton alPulsar={() => cambiar({ rutaCompartida: null })}>{t("Dejar de compartir", "Stop sharing")}</Boton>
              </div>
            </>
          ) : (
            <>
              <p>{t("Ninguna carpeta de tu computadora está a la vista de la cápsula.", "No folder from your computer is visible to the capsule.")}</p>
              <div class="fila"><Boton alPulsar={() => void elegirCarpeta()}>{t("Compartir una carpeta…", "Share a folder…")}</Boton></div>
            </>
          )}
        </Seccion>
        <Seccion titulo={t("Esclusa de carga", "Cargo airlock")} listo={config.esclusa}>
          {config.esclusa
            ? <ContenidoEsclusa capsula={c} conTitulo={false} />
            : <p>{t("Desconectada: no se pueden pasar archivos arrastrándolos. Conéctala abajo, en Integración.", "Disconnected: files can't be moved by dragging them. Connect it below, under Integration.")}</p>}
        </Seccion>
        <Seccion titulo={t("Integración", "Integration")} listo>
          <Integracion config={config} alCambiar={cambiar} />
        </Seccion>
        <div class="lecturas">
          <Lectura etiqueta={t("Procesadores", "Processors")} valor={String(config.cpus)} />
          <Lectura etiqueta="RAM" valor={formato.memoria(config.memoriaMB)} />
          <Lectura etiqueta={t("Disco usado", "Disk used")} valor={`${formato.bytes(c.usoDisco)} / ${config.discoGB} GB`} />
        </div>
      </div>
    </Panel>
  );
}

/** Lo que comparten la computadora y la cápsula: sonido, portapapeles, archivos y teclas. */
export function Integracion({ config: c, alCambiar }: { config: ConfigCapsula; alCambiar: (cambios: Partial<ConfigCapsula>) => void }) {
  return (
    <>
      <Palanca encendida={c.audio} alCambiar={(audio) => alCambiar({ audio })}>{t("Sonido de la cápsula en tus bocinas", "Capsule sound on your speakers")}</Palanca>
      <Palanca encendida={c.microfono} desactivada={!c.audio} alCambiar={(microfono) => alCambiar({ microfono })}>{t("Prestarle tu micrófono", "Lend it your microphone")}</Palanca>
      <Palanca encendida={c.portapapeles} alCambiar={(portapapeles) => alCambiar({ portapapeles })}
        ayuda={t("Usa el agente SPICE dentro de la cápsula: spice-vdagent en Linux, virtio-win-guest-tools en Windows.", "Uses the SPICE agent inside the capsule: spice-vdagent on Linux, virtio-win-guest-tools on Windows.")}>
        {t("Copiar y pegar texto entre los dos", "Copy and paste text between both")}</Palanca>
      <Palanca encendida={c.esclusa} alCambiar={(esclusa) => alCambiar({ esclusa })}>{t("Esclusa de carga: pasar archivos arrastrándolos", "Cargo airlock: move files by dragging them")}</Palanca>
      <Palanca encendida={c.atajosDelSistema} alCambiar={(atajosDelSistema) => alCambiar({ atajosDelSistema })}>
        {t("A pantalla completa, mandarle Alt+Tab y la tecla Windows", "In full screen, send it Alt+Tab and the Windows key")}</Palanca>
    </>
  );
}

function Seccion(p: { titulo: string; listo: boolean; children: ComponentChildren }) {
  return (
    <section class="punto">
      <i class="luz" data-luz={p.listo ? "exito" : "apagada"} aria-hidden="true" />
      <div>
        <h3>{p.titulo}</h3>
        {p.children}
      </div>
    </section>
  );
}

export function Enlace(p: { url: string; children: ComponentChildren }) {
  return <button type="button" class="enlace" title={t("Se abre en tu navegador.", "Opens in your browser.")} onClick={() => void pedir("abrirEnlace", p.url)}>{p.children}</button>;
}

/** Aviso cuando la carpeta compartida deja a la vista todo el disco o toda la carpeta personal. */
export function AvisoCarpetaAmplia({ ruta, soloLectura }: { ruta: string; soloLectura: boolean }) {
  const disco = /^(\/|[A-Za-z]:\\?)$/.test(ruta);
  const personal = /^(\/home\/[^/]+|\/home|\/var\/home\/[^/]+|[A-Za-z]:\\Users(\\[^\\]+)?)[\\/]?$/.test(ruta);
  if (!disco && !personal) return null;
  const que = disco ? t("todo el disco de tu computadora", "your computer's whole disk") : t("toda tu carpeta personal", "your whole home folder");
  return (
    <p class={soloLectura ? "" : "malo"}>{soloLectura
      ? t(`La cápsula podrá leer ${que}. Mejor comparte solo la carpeta que necesites.`, `The capsule will be able to read ${que}. It's better to share only the folder you need.`)
      : t(`Compartes ${que} y la cápsula puede cambiarlo: un programa de dentro podría modificar o borrar tus archivos. Elige una carpeta concreta o activa «Solo lectura».`,
          `You're sharing ${que} and the capsule can change it: a program inside could modify or delete your files. Pick a specific folder or turn on “Read-only”.`)}</p>
  );
}

function TarjetaSuspendida({ id }: { id: string }) {
  return (
    <div class="nota">
      <Anunciador activo color="lectura">{t("Suspendida", "Suspended")}</Anunciador>
      <p>{t("La cápsula guardó su memoria al suspenderse. Al lanzarla, continúa donde se quedó. Si cambias su equipo (CPU, RAM, ISO, pantalla, sonido o portapapeles), ese estado se descarta.",
        "The capsule saved its memory when suspended. Launch it to continue where it left off. Changing its hardware (CPU, RAM, ISO, display, sound or clipboard) discards that state.")}</p>
      <Boton alPulsar={() => void pedir("descartarEstado", id)}>{t("Descartar estado guardado", "Discard saved state")}</Boton>
    </div>
  );
}

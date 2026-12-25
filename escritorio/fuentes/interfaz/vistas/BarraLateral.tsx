import type { Capsula } from "../../comun/tipos.ts";
import { IconoCapsula } from "../componentes/IconoCapsula.tsx";
import { Anunciador, Boton, Comando, Deslizador, Eleccion, Palanca, Panel, Posiciones, Rotulo } from "../componentes/Instrumentos.tsx";
import { Parche } from "../componentes/Parche.tsx";
import { estaActiva, fijar, local, pedir, t, textoEstado, useEstado } from "../estado.ts";
import { temas } from "../temas.ts";

/** Consola lateral: placa con el nombre, lista de misiones y ajustes de la cabina. */
export function BarraLateral() {
  const { capsulas, trabajando } = useEstado();
  const importar = async () => {
    const id = await pedir("importar");
    if (id) fijar({ seleccion: id });
  };
  return (
    <aside class="lateral">
      <Panel clase="placa">
        <IconoCapsula tamano={46} />
        <p><small>Andromeda</small><b class="titulo">CAPSULE</b></p>
      </Panel>
      <Panel clase="misiones">
        <Rotulo>{t("Misiones", "Missions")}</Rotulo>
        <ul class="lista-misiones">
          {capsulas.map((c) => <li key={c.config.id}><FilaCapsula capsula={c} /></li>)}
        </ul>
        <Boton tono="principal" expandir desactivado={trabajando !== null} alPulsar={() => fijar({ hoja: { tipo: "nueva" } })}>{t("Nueva cápsula", "New capsule")}</Boton>
        <Boton expandir desactivado={trabajando !== null} alPulsar={() => void importar()}>{t("Importar cápsula…", "Import capsule…")}</Boton>
      </Panel>
      <PlacaArranqueSeguro />
      <PlacaAceleracion />
      <PlacaActualizacion />
      <Cabina />
    </aside>
  );
}

function FilaCapsula({ capsula: c }: { capsula: Capsula }) {
  const elegida = local.seleccion === c.config.id;
  return (
    <button type="button" class="fila-capsula" aria-current={elegida ? "true" : undefined} onClick={() => fijar({ seleccion: c.config.id })}>
      <Parche nombre={c.config.nombre} tamano={38} />
      <span class="nombre"><b>{c.config.nombre}</b><small>{textoEstado(c)}</small></span>
      <i class="luz" data-luz={luz(c)} aria-hidden="true" />
    </button>
  );
}

/** Verde en órbita, ámbar en pausa o en transición, rojo con falla. */
function luz(c: Capsula): string {
  if (c.estado === "orbita") return "exito";
  if (estaActiva(c)) return "acento";
  if (c.desconectada) return "falta";
  if (c.aviso) return "peligro";
  return c.suspendida ? "lectura" : "apagada";
}

function Cabina() {
  const { ajustes: a, actualizacion, version } = useEstado();
  const cambiar = (cambios: Partial<typeof a>) => void pedir("fijarAjustes", cambios);
  const ocupado = actualizacion.fase === "buscando" || actualizacion.fase === "descargando";
  return (
    <Panel clase="cabina">
      <Rotulo>{t("Cabina", "Cockpit")}</Rotulo>
      <Eleccion valor={a.tema} etiqueta={t("Tema", "Theme")} opciones={temas.map((x) => [x.id, x.nombre[a.idioma]])} alCambiar={(tema) => cambiar({ tema })} />
      <label class="campo-deslizador">
        <span>{t("Transparencia de paneles", "Panel transparency")}</span>
        <Deslizador valor={Math.round((1 - a.opacidadPaneles) * 100)} minimo={0} maximo={75} paso={1} etiqueta={t("Transparencia de paneles", "Panel transparency")}
          alCambiar={(v) => cambiar({ opacidadPaneles: 1 - v / 100 })} />
      </label>
      <Palanca encendida={a.fondoAnimado} alCambiar={(fondoAnimado) => cambiar({ fondoAnimado })}>{t("Fondo animado", "Animated background")}</Palanca>
      <Palanca encendida={a.sonidos} alCambiar={(sonidos) => cambiar({ sonidos })}>{t("Sonidos de misión", "Mission sounds")}</Palanca>
      <Palanca encendida={a.actualizarSola} alCambiar={(actualizarSola) => cambiar({ actualizarSola })}>{t("Actualizar sola", "Update automatically")}</Palanca>
      <div class="fila entre">
        <small role="status">{textoActualizacion(version, actualizacion)}</small>
        <Boton desactivado={ocupado} alPulsar={() => void pedir("buscarActualizacion")}>{t("Buscar", "Check")}</Boton>
      </div>
      <div class="fila entre">
        <Posiciones valor={a.idioma} etiqueta={t("Idioma", "Language")} opciones={[["es", "ES"], ["en", "EN"]]} alCambiar={(idioma) => cambiar({ idioma })} />
        <Boton alPulsar={() => fijar({ hoja: { tipo: "manual" } })}>Manual</Boton>
      </div>
    </Panel>
  );
}

function textoActualizacion(version: string, a: ReturnType<typeof useEstado>["actualizacion"]): string {
  switch (a.fase) {
    case "quieto":
      return t(`Versión ${version}`, `Version ${version}`);
    case "buscando":
      return t("Buscando versiones…", "Checking for versions…");
    case "alDia":
      return t(`Versión ${version}, al día`, `Version ${version}, up to date`);
    case "disponible":
      return t(`Hay una versión nueva: ${a.version}`, `There's a new version: ${a.version}`);
    case "descargando":
      return t(`Bajando la ${a.version}: ${a.porcentaje} %`, `Downloading ${a.version}: ${a.porcentaje}%`);
    case "lista":
      return t(`La ${a.version} está lista`, `${a.version} is ready`);
    case "falla":
      return a.mensaje ?? "";
  }
}

/** Aviso de versión nueva: llega como una transmisión desde la Tierra. */
function PlacaActualizacion() {
  const { actualizacion: a, ajustes, capsulas } = useEstado();
  if (a.fase !== "lista" && !(a.fase === "disponible" && !ajustes.actualizarSola)) return null;
  const enOrbita = capsulas.some(estaActiva);
  return (
    <Panel clase="aviso-placa">
      <Anunciador activo color="exito" parpadea>{t("Transmisión", "Transmission")}</Anunciador>
      <b class="titulo mediano">{t(`Llegó la versión ${a.version}`, `Version ${a.version} arrived`)}</b>
      {a.fase === "disponible" ? (
        <Boton tono="principal" expandir alPulsar={() => void pedir("descargarActualizacion")}>{t("Descargar", "Download")}</Boton>
      ) : (
        <>
          <p>{a.alCerrar
            ? t("Se instala sola cuando cierres la app.", "It installs itself when you quit the app.")
            : t("Para instalarla, tu sistema te pedirá la contraseña.", "To install it, your system will ask for your password.")}</p>
          <Boton tono="principal" expandir desactivado={enOrbita} alPulsar={() => void pedir("instalarActualizacion")}
            ayuda={enOrbita ? t("Apaga o suspende las cápsulas en órbita antes de actualizar.", "Shut down or suspend the capsules in orbit before updating.") : undefined}>
            {t("Reiniciar y actualizar", "Restart and update")}
          </Boton>
        </>
      )}
    </Panel>
  );
}

function PlacaArranqueSeguro() {
  const { arranqueSeguro } = useEstado();
  if (!arranqueSeguro) return null;
  return (
    <Panel clase="aviso-placa">
      <Anunciador activo color="acento">{t("Arranque seguro", "Safe start")}</Anunciador>
      <p>{t("La vez pasada la app se cerró sola al abrir. Para que pudieras entrar, volví al tema Sala de control y dejé el fondo sin dibujo.",
        "Last time the app closed by itself while opening. So you could get in, I went back to the Control Room theme and left the background blank.")}</p>
      <Boton expandir alPulsar={() => void pedir("quitarArranqueSeguro")}>{t("Volver a la normalidad", "Back to normal")}</Boton>
    </Panel>
  );
}

/** Sin el hipervisor del sistema las cápsulas arrancan, pero muy lento: aquí se dice cómo encenderlo. */
function PlacaAceleracion() {
  const { aceleracion: a, plataforma } = useEstado();
  if (a.tipo !== "falta") return null;
  const windows = plataforma === "win32";
  return (
    <Panel clase="aviso-placa">
      <Anunciador activo color="acento">{t("Sin aceleración", "No acceleration")}</Anunciador>
      <p>{t("Las cápsulas arrancan, pero muy lento.", "Capsules start, but very slowly.")} {explicar(a.causa, windows)}</p>
      {windows && a.causa === "sinFuncion" && (
        <Boton tono="principal" expandir alPulsar={() => void pedir("activarHipervisor")}>{t("Activarla", "Turn it on")}</Boton>
      )}
      {windows && a.causa === "reiniciar" && (
        <Boton tono="principal" expandir alPulsar={() => void pedir("reiniciarComputadora")}>{t("Reiniciar…", "Restart…")}</Boton>
      )}
      {!windows && a.causa === "sinPermiso" && <Comando texto="sudo usermod -aG kvm $USER" />}
      {!windows && a.causa === "sinFuncion" && <Comando texto="sudo modprobe kvm_intel || sudo modprobe kvm_amd" />}
      <Boton expandir alPulsar={() => void pedir("revisarAceleracion")}>{t("Revisar de nuevo", "Check again")}</Boton>
    </Panel>
  );
}

function explicar(causa: string, windows: boolean): string {
  switch (causa) {
    case "apagada":
      return t("La virtualización del procesador está apagada: enciéndela en el BIOS o UEFI de tu computadora (suele llamarse Intel VT-x, AMD-V o SVM).",
        "The processor's virtualization is off: turn it on in your computer's BIOS or UEFI (usually called Intel VT-x, AMD-V or SVM).");
    case "sinPermiso":
      return t("Tu usuario no tiene permiso para usar KVM. Pega esto en la terminal y vuelve a iniciar sesión:",
        "Your user isn't allowed to use KVM. Paste this into the terminal, then log in again:");
    case "sinFuncion":
      return windows
        ? t("Falta activar una función de Windows: la Plataforma del hipervisor. Windows te pedirá permiso y después hay que reiniciar.",
            "A Windows feature needs to be turned on: the Hypervisor Platform. Windows will ask for permission, and then you need to restart.")
        : t("Linux no cargó KVM. Pega esto en la terminal; si responde que no se puede, enciende la virtualización en el BIOS.",
            "Linux didn't load KVM. Paste this into the terminal; if it says it can't, turn on virtualization in the BIOS.");
    case "reiniciar":
      return t("La Plataforma del hipervisor ya está activada: reinicia la computadora para que empiece a funcionar.",
        "The Hypervisor Platform is already on: restart the computer so it starts working.");
    default:
      return t("QEMU no pudo usar el hipervisor de tu sistema.", "QEMU couldn't use your system's hypervisor.");
  }
}

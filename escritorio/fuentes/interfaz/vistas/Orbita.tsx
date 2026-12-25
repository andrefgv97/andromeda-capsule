import { useState } from "preact/hooks";
import * as formato from "../../comun/formato.ts";
import type { Capsula } from "../../comun/tipos.ts";
import { Boton, Comando, Deslizador, MedidorOxigeno, Palanca, Panel, Rotulo } from "../componentes/Instrumentos.tsx";
import { pedir, t, useEstado } from "../estado.ts";
import { ContenidoEsclusa, DireccionCarpetas } from "./PanelEsclusa.tsx";

const nombreDe = (ruta: string) => ruta.split(/[\\/]/).pop() ?? ruta;

/** La columna de instrumentos de una cápsula en órbita: oxígeno (RAM), esclusa y lector de discos. */
export function ColumnaOrbita({ capsula: c }: { capsula: Capsula }) {
  const { plataforma } = useEstado();
  const { config } = c;
  const [arrastrando, setArrastrando] = useState<number | null>(null);
  const asignada = config.memoriaMB;
  const objetivo = arrastrando ?? c.objetivoMB;
  // En Windows, QEMU no puede regresar RAM a la computadora: el medidor marca la que usa el sistema de la cápsula.
  const sinValvula = plataforma === "win32";
  const usada = c.usadaMB;
  const cambiarISO = async () => {
    const ruta = await pedir("elegirISO");
    if (ruta) void pedir("cambiarISO", config.id, ruta);
  };
  return (
    <div class="columna orbita">
      <Panel>
        <Rotulo>{t("Oxígeno · RAM", "Oxygen · RAM")}</Rotulo>
        {sinValvula ? (
          <>
            <MedidorOxigeno fraccion={(usada ?? 0) / asignada} usada={null} valor={usada === null ? "—" : formato.memoria(Math.round(usada / 102.4) * 102.4)}
              detalle={t(`de ${formato.memoria(asignada)}`, `of ${formato.memoria(asignada)}`)} />
            <p>{usada === null
              ? t("La aguja se mueve cuando el sistema de la cápsula termina de arrancar.", "The needle moves once the capsule's system finishes booting.")
              : t("La aguja marca cuánta RAM usa el sistema de la cápsula.", "The needle shows how much RAM the capsule's system is using.")}</p>
          </>
        ) : (
          <>
            <MedidorOxigeno fraccion={objetivo / asignada} usada={usada === null ? null : usada / asignada} valor={formato.memoria(objetivo)}
              detalle={t(`de ${formato.memoria(asignada)}`, `of ${formato.memoria(asignada)}`)} />
            <p>{usada === null
              ? t("La aguja marca cuánta RAM le prestas a la cápsula.", "The needle shows how much RAM you lend the capsule.")
              : t(`La aguja marca la RAM que le prestas; el arco, la que usa ahora (${formato.memoria(Math.round(usada / 102.4) * 102.4)}).`,
                  `The needle shows the RAM you lend it; the arc, what it uses now (${formato.memoria(Math.round(usada / 102.4) * 102.4)}).`)}</p>
            <Palanca encendida={c.valvulaAutomatica} alCambiar={(x) => void pedir("valvula", config.id, x)}>{t("Válvula automática", "Automatic valve")}</Palanca>
            <p class={c.presion === "normal" ? "" : "malo"}>{textoPresion(c)}</p>
            <Deslizador valor={objetivo} minimo={c.minimoMB} maximo={asignada} paso={256} etiqueta={t("RAM prestada", "Lent RAM")} texto={formato.memoria(objetivo)}
              desactivado={c.valvulaAutomatica || c.estado !== "orbita"}
              alCambiar={(mb) => {
                setArrastrando(mb);
                void pedir("fijarGlobo", config.id, mb).then(() => setArrastrando(null));
              }} />
            <div class="fila entre cifras"><span>{formato.memoria(c.minimoMB)}</span><span>{formato.memoria(asignada)}</span></div>
          </>
        )}
        {c.externa && <p>{t(`Corre desde «${c.lugar}»: no lo desconectes mientras la cápsula esté en órbita.`, `Running from “${c.lugar}”: don't disconnect it while the capsule is in orbit.`)}</p>}
      </Panel>
      {(config.esclusa || config.rutaCompartida) && (
        <Panel>
          {config.esclusa ? <ContenidoEsclusa capsula={c} conTitulo /> : <Rotulo>{t("Carpeta compartida", "Shared folder")}</Rotulo>}
          <DireccionCarpetas direccion={c.direccionCarpetas} />
        </Panel>
      )}
      {config.sistema === "linux" && c.direccionPortapapeles && <Portapapeles direccion={c.direccionPortapapeles} />}
      <Panel>
        <Rotulo>{t("Lector de discos", "Disc drive")}</Rotulo>
        <p class="recortada" title={c.isoPuesta ?? undefined}>{c.isoPuesta ? nombreDe(c.isoPuesta) : t("Vacío", "Empty")}</p>
        <div class="fila">
          <Boton expandir alPulsar={() => void cambiarISO()}>{c.isoPuesta ? t("Cambiar…", "Change…") : t("Poner ISO…", "Insert ISO…")}</Boton>
          {c.isoPuesta && <Boton expandir alPulsar={() => void pedir("cambiarISO", config.id, null)}>{t("Sacar", "Eject")}</Boton>}
        </div>
      </Panel>
    </div>
  );
}

/** El agente SPICE no entiende el portapapeles de Wayland: en KDE Plasma pega, pero lo que se copia dentro no sale. */
function Portapapeles({ direccion }: { direccion: string }) {
  const comando = "mkdir -p ~/.config/systemd/user && printf '%s\\n' '[Unit]' 'PartOf=graphical-session.target' '[Service]' "
    + `'ExecStart=/usr/bin/wl-paste --type text --watch curl -s -T - ${direccion}' 'Restart=on-failure' '[Install]' 'WantedBy=graphical-session.target' `
    + "> ~/.config/systemd/user/portapapeles-capsula.service && systemctl --user enable --now portapapeles-capsula";
  return (
    <Panel>
      <Rotulo>{t("Portapapeles", "Clipboard")}</Rotulo>
      <details>
        <summary>{t("¿No llega aquí lo que copias en la cápsula?", "Doesn't what you copy in the capsule get here?")}</summary>
        <p>{t("Pasa con KDE Plasma en Wayland, como en Andromeda Linux. Copia este comando y pégalo una vez en la terminal de la cápsula:",
          "It happens with KDE Plasma on Wayland, as in Andromeda Linux. Copy this command and paste it once in the capsule's terminal:")}</p>
        <Comando texto={comando} />
      </details>
    </Panel>
  );
}

function textoPresion(c: Capsula): string {
  if (c.presion === "normal") return t("Memoria de tu computadora: tranquila.", "Your computer's memory: calm.");
  const alta = c.presion === "aviso";
  const texto = alta ? t("Memoria de tu computadora: queda poca.", "Your computer's memory: running low.") : t("Memoria de tu computadora: casi se acaba.", "Your computer's memory: almost gone.");
  if (!c.valvulaAutomatica) return texto;
  return `${texto} ${alta ? t("La válvula devuelve una cuarta parte.", "The valve returns a quarter.") : t("La válvula devuelve la mitad.", "The valve returns half.")}`;
}

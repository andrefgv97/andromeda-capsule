import { useEffect, useRef } from "preact/hooks";
import * as formato from "../../comun/formato.ts";
import type { Capsula } from "../../comun/tipos.ts";
import { Anunciador, Boton, BotonAbortar, CuentaRegresiva, Panel, TiempoMision } from "../componentes/Instrumentos.tsx";
import { Parche } from "../componentes/Parche.tsx";
import { estaActiva, pedir, preguntar, t, textoEstado, useEstado } from "../estado.ts";
import { MenuTeclas, Pantalla, type MandosPantalla } from "../pantalla/Pantalla.tsx";
import { ColumnaTierra } from "./ColumnaTierra.tsx";
import { ColumnaOrbita } from "./Orbita.tsx";
import { ListaPrevuelo } from "./Prevuelo.tsx";

/** La consola de una cápsula: en tierra, la lista de prevuelo; en órbita, su pantalla y sus instrumentos. */
export function VistaCapsula({ capsula: c }: { capsula: Capsula }) {
  const mandos = useRef<MandosPantalla | null>(null);
  const activa = estaActiva(c);
  return (
    <main class="consola">
      <Cabecera capsula={c} />
      {c.desconectada ? (
        <TarjetaDesconectada capsula={c} />
      ) : (
        <div class="cuerpo">
          {activa ? (
            <>
              <div class="monitor">
                <Pantalla key={c.lanzamiento} capsula={c} mandos={mandos} />
                {c.lanzamiento !== null && <CuentaRegresiva key={`cuenta${c.lanzamiento}`} lanzamiento={c.lanzamiento} />}
              </div>
              <ColumnaOrbita capsula={c} />
            </>
          ) : (
            <>
              <ListaPrevuelo capsula={c} />
              <ColumnaTierra capsula={c} />
            </>
          )}
        </div>
      )}
      {!c.desconectada && <BarraMandos capsula={c} mandos={mandos} />}
    </main>
  );
}

function Cabecera({ capsula: c }: { capsula: Capsula }) {
  useEstado();
  const { config } = c;
  const activa = estaActiva(c);
  const enTransicion = c.estado === "arrancando" || c.estado === "restaurando" || c.estado === "apagando" || c.estado === "suspendiendo";
  return (
    <Panel clase="cabecera">
      <Parche nombre={config.nombre} tamano={74} />
      <div class="identidad">
        <h1 class="titulo" title={config.nombre}>{config.nombre}</h1>
        <span class="solo-lector" role="status">{textoEstado(c)}</span>
        <p>{config.sistema === "windows" ? "Windows 11" : "Linux"} · {config.cpus} CPU · {formato.memoria(config.memoriaMB)} RAM · {config.discoGB} GB</p>
        {c.aviso && (
          <p class="mensaje malo" role="alert">{c.aviso}
            <button type="button" class="enlace" onClick={() => void pedir("mostrarRegistro", config.id)}>{t("Ver registro", "Show log")}</button>
            <button type="button" class="enlace" onClick={() => void pedir("olvidarAviso", config.id)}>{t("Ocultar", "Hide")}</button>
          </p>
        )}
        {!c.aviso && c.emulada && <p class="mensaje malo">{t("Sin aceleración: el procesador va emulado y la cápsula es muy lenta.", "No acceleration: the processor is emulated and the capsule is very slow.")}</p>}
      </div>
      <div class="tablero">
        {activa ? <TiempoMision inicio={c.inicio} /> : <span class="rotulo estado">{textoEstado(c)}</span>}
        <div class="anunciadores">
          <Anunciador activo={activa} color="exito">{t("Energía", "Power")}</Anunciador>
          <Anunciador activo={c.estado === "orbita"} color="exito">{t("Órbita", "Orbit")}</Anunciador>
          <Anunciador activo={c.estado === "pausa" || enTransicion} color="acento" parpadea={enTransicion}>{t("Pausa", "Hold")}</Anunciador>
          <Anunciador activo={activa && c.objetivoMB < config.memoriaMB} color="lectura">{t("Globo", "Balloon")}</Anunciador>
          <Anunciador activo={c.aviso !== null || c.presion === "critica"} color="peligro" parpadea>{t("Alerta", "Caution")}</Anunciador>
        </div>
      </div>
    </Panel>
  );
}

function BarraMandos({ capsula: c, mandos }: { capsula: Capsula; mandos: { current: MandosPantalla | null } }) {
  const { trabajando } = useEstado();
  const id = c.config.id;
  const activa = estaActiva(c);
  const lanzar = () => void pedir("lanzar", id);
  useEffect(() => {
    if (activa || trabajando) return;
    const atajo = (e: KeyboardEvent) => {
      if (e.key === "Enter" && e.ctrlKey && !document.querySelector("dialog[open]")) lanzar();
    };
    addEventListener("keydown", atajo);
    return () => removeEventListener("keydown", atajo);
  }, [activa, trabajando, id]);
  if (!activa) {
    return (
      <Panel clase="mandos">
        <Boton tono="principal" clase="lanzar" desactivado={trabajando !== null} alPulsar={lanzar}>{c.suspendida ? t("Continuar misión", "Continue mission") : t("Lanzar", "Launch")}</Boton>
        <small>{t("Ctrl + Enter también lanza", "Ctrl + Enter also launches")}</small>
      </Panel>
    );
  }
  const quieta = c.estado !== "orbita";
  return (
    <Panel clase="mandos">
      {c.estado === "pausa"
        ? <Boton tono="principal" alPulsar={() => void pedir("reanudar", id)}>{t("Reanudar", "Resume")}</Boton>
        : <Boton desactivado={quieta} alPulsar={() => void pedir("pausar", id)}>{t("Pausa", "Hold")}</Boton>}
      <Boton desactivado={quieta} alPulsar={() => void pedir("apagar", id)}
        ayuda={t("Le pide a la cápsula que se apague sola, como el botón de encendido de una PC.", "Asks the capsule to shut itself down, like a PC's power button.")}>{t("Apagar", "Shut down")}</Boton>
      <Boton desactivado={c.sinSuspender !== null || (quieta && c.estado !== "pausa")} alPulsar={() => void pedir("suspender", id)}
        ayuda={c.sinSuspender ?? t("Guarda la memoria de la cápsula y la apaga. Al lanzarla, continúa donde estaba.", "Saves the capsule's memory and powers it off. Launch it again to continue where it was.")}>{t("Suspender", "Suspend")}</Boton>
      <span class="hueco" />
      <MenuTeclas mandos={mandos} />
      <Boton alPulsar={() => mandos.current?.pantallaCompleta()}>{t("Pantalla completa", "Full screen")}</Boton>
      <BotonAbortar alAbortar={() => void pedir("abortar", id)} />
    </Panel>
  );
}

/** La cápsula vive en un disco que no está conectado: pérdida de señal. */
function TarjetaDesconectada({ capsula: c }: { capsula: Capsula }) {
  const { config } = c;
  const quitar = async () => {
    if (await preguntar(t(`¿Quitar «${config.nombre}» de la lista?`, `Remove “${config.nombre}” from the list?`),
      t("La cápsula se queda en su disco. Para volver a usarla, conecta el disco y búscala con Importar cápsula…", "The capsule stays on its disk. To use it again, connect the disk and find it with Import capsule…"),
      t("Quitar de la lista", "Remove from list"))) void pedir("eliminar", config.id);
  };
  return (
    <Panel clase="vacia sin-senal">
      <Parche nombre={config.nombre} tamano={170} />
      <div>
        <Anunciador activo color="peligro" parpadea>{t("Sin señal", "No signal")}</Anunciador>
        <h2 class="titulo grande">{t("Pérdida de señal", "Loss of signal")}</h2>
        <p>{t(`Esta cápsula vive en «${c.lugar}», que no está conectado. Conéctalo y aparecerá sola.`, `This capsule lives on “${c.lugar}”, which isn't connected. Plug it in and it will show up on its own.`)}</p>
        <p><code>{c.ruta}</code></p>
        <p>{t("Si la moviste a otra carpeta, búscala con Importar cápsula…", "If you moved it to another folder, find it with Import capsule…")}</p>
        <div class="fila">
          <Boton alPulsar={() => void pedir("buscarDiscos")}>{t("Buscar de nuevo", "Look again")}</Boton>
          <Boton tono="peligro" alPulsar={() => void quitar()}>{t("Quitar de la lista", "Remove from list")}</Boton>
        </div>
      </div>
    </Panel>
  );
}

import type { ComponentChildren } from "preact";
import { useEffect, useRef, useState } from "preact/hooks";
import * as formato from "../../comun/formato.ts";
import type { Capsula, ConfigCapsula, RevisionDestino, Sistema } from "../../comun/tipos.ts";
import { Hoja } from "../componentes/Hoja.tsx";
import { Boton, Deslizador, Eleccion, Palanca, Posiciones, Rotulo, Tornillos } from "../componentes/Instrumentos.tsx";
import { Parche } from "../componentes/Parche.tsx";
import { fijar, pedir, preguntar, t, useEstado } from "../estado.ts";
import { DescargaLinux } from "./DescargaLinux.tsx";
import { AvisoCarpetaAmplia, Enlace, Integracion } from "./Prevuelo.tsx";

const resoluciones = ["1280×800", "1366×768", "1440×900", "1600×900", "1920×1080", "1920×1200", "2560×1440", "3840×2160"];
const nombreDe = (ruta: string) => ruta.split(/[\\/]/).pop() ?? ruta;
const cerrar = () => fijar({ hoja: null });

/** Hoja para preparar una cápsula nueva o cambiar los ajustes de una que ya existe. */
export function Formulario({ original }: { original: Capsula | null }) {
  const { equipo, plataforma, trabajando, linux } = useEstado();
  const [c, setC] = useState<ConfigCapsula | null>(original?.config ?? null);
  const [disco, setDisco] = useState("");
  const [destino, setDestino] = useState<string | null>(null);
  const [revision, setRevision] = useState<RevisionDestino | null>(null);
  const [esperaISO, setEsperaISO] = useState(false);
  /** Ya se intentó guardar: a partir de ahí se señala lo que falta. */
  const [intentado, setIntentado] = useState(false);
  const inicial = useRef("");
  const nueva = original === null;

  const empezar = async (sistema: Sistema) => {
    const borrador = await pedir("borrador", sistema);
    if (!borrador) return;
    setC((antes) => {
      const nuevo = { ...borrador, nombre: antes?.nombre ?? "", rutaCompartida: antes?.rutaCompartida ?? null };
      if (!antes) inicial.current = JSON.stringify(nuevo);
      return nuevo;
    });
    setDisco(String(borrador.discoGB));
  };
  useEffect(() => {
    if (nueva) void empezar("linux");
    else inicial.current = JSON.stringify(original.config);
  }, []);
  useEffect(() => {
    if (!nueva || !c) return;
    let vigente = true;
    void window.andromeda.pedir("revisarDestino", destino, c.discoGB).then((r) => vigente && setRevision(r));
    return () => void (vigente = false);
  }, [destino, c?.discoGB]);
  // La ISO que se descargó con el formulario abierto se conecta al borrador.
  useEffect(() => {
    if (!esperaISO || !c) return;
    if (linux.fase === "listo" && linux.isoLocal && !linux.hayNueva) {
      setEsperaISO(false);
      if (!c.rutaISO) cambiar({ rutaISO: linux.isoLocal });
    } else if (linux.fase === "descargando" || linux.fase === "revisando") return;
  }, [linux.fase, linux.isoLocal]);
  useEffect(() => {
    if (nueva && linux.fase === "descargando") setEsperaISO(true);
  }, [linux.fase]);

  if (!c) return null;
  const cambiar = (cambios: Partial<ConfigCapsula>) => setC((antes) => ({ ...antes!, ...cambios }));
  const windows = c.sistema === "windows";
  const minimo = windows ? 64 : 8;
  const gb = Number(disco);
  const discoBien = !nueva || (/^\d+$/.test(disco) && gb >= minimo && gb <= 4096);
  const escribirDisco = (texto: string) => {
    const digitos = texto.replace(/\D/g, "").slice(0, 5);
    setDisco(digitos);
    if (Number(digitos) >= minimo && Number(digitos) <= 4096) cambiar({ discoGB: Number(digitos) });
  };
  const guardar = async () => {
    if (nueva) {
      const id = await pedir("crear", c, destino);
      if (id) fijar({ hoja: null, seleccion: id });
    } else if (await pedir("actualizar", c)) {
      cerrar();
    }
  };
  const elegir = async (accion: "elegirISO" | "elegirCarpeta" | "elegirDestino", poner: (ruta: string) => void) => {
    const ruta = await pedir(accion);
    if (ruta) poner(ruta);
  };
  const minimaGB = windows ? 4 : 1;
  const maximaGB = Math.max(minimaGB, Math.floor(equipo.memoriaMaximaMB / 1024));
  const resolucion = `${c.anchoPantalla}×${c.altoPantalla}`;
  const conNombre = c.nombre.trim() !== "";
  const listo = conNombre && discoBien && !(nueva && revision?.error);
  /** Esc se aprieta sin querer: si ya hay algo escrito, primero pregunta. */
  const alEscapar = async () => {
    if (JSON.stringify(c) === inicial.current) cerrar();
    else if (await preguntar(t("¿Descartar lo que cambiaste?", "Discard what you changed?"),
      nueva ? t("La cápsula todavía no se crea.", "The capsule hasn't been created yet.") : t("Los ajustes de la cápsula se quedan como estaban.", "The capsule's settings stay as they were."),
      t("Descartar", "Discard"), t("Seguir aquí", "Keep going"))) cerrar();
  };

  return (
    <Hoja clase="formulario" etiqueta={nueva ? t("Nueva misión", "New mission") : t("Ajustes de misión", "Mission settings")} alCerrar={() => void alEscapar()}>
      <form noValidate onSubmit={(e) => {
        e.preventDefault();
        if (listo) void guardar();
        else {
          setIntentado(true);
          document.getElementById(conNombre ? "disco" : "nombre")?.focus();
        }
      }}>
        <Tornillos />
        <header>
          <Parche nombre={c.nombre || "Andromeda"} tamano={64} />
          <div>
            <Rotulo>{nueva ? t("Nueva misión", "New mission") : t("Ajustes de misión", "Mission settings")}</Rotulo>
            <h1 class="titulo">{nueva ? t("Prepara la cápsula", "Prepare the capsule") : original.config.nombre}</h1>
          </div>
        </header>
        <div class="recorrido campos">
          {plataforma === "linux" && (
            <Campo nombre={t("Sistema", "System")}>
              {nueva
                ? <Posiciones valor={c.sistema} etiqueta={t("Sistema", "System")} opciones={[["linux", "Linux"], ["windows", "Windows 11"]]} alCambiar={(x) => void empezar(x)} />
                : <p class="firme">{windows ? "Windows 11" : "Linux"}</p>}
              {windows && <p>{t("Experimental: con TPM 2.0 y firmware UEFI. Hace falta la ISO de Microsoft y tu propia licencia.", "Experimental: with TPM 2.0 and UEFI firmware. You need Microsoft's ISO and your own license.")}</p>}
            </Campo>
          )}
          <Campo nombre={t("Nombre", "Name")} para="nombre">
            <input id="nombre" name="nombre" type="text" value={c.nombre} maxLength={80} autoFocus={nueva} autocomplete="off" spellcheck={false}
              aria-invalid={intentado && !conNombre} aria-describedby="ayuda-nombre"
              placeholder={windows ? t("Por ejemplo: Windows de trabajo", "For example: Work Windows") : t("Por ejemplo: Linux de pruebas", "For example: Test Linux")}
              onInput={(e) => cambiar({ nombre: e.currentTarget.value })} />
            <p id="ayuda-nombre" class="malo" role="alert" hidden={!intentado || conNombre}>{t("Ponle un nombre a la cápsula.", "Give the capsule a name.")}</p>
          </Campo>
          <Campo nombre={t("Procesadores", "Processors")} para="cpus">
            <div class="fila">
              <input id="cpus" name="cpus" type="number" autocomplete="off" min={windows ? 2 : 1} max={equipo.cpuMaximo} value={c.cpus} class="numero"
                onInput={(e) => {
                  const n = Math.round(Number(e.currentTarget.value));
                  if (n >= 1) cambiar({ cpus: Math.min(equipo.cpuMaximo, n) });
                }} />
              <span>{equipo.nucleos < equipo.hilos
                ? t(`de ${equipo.hilos} hilos · ${equipo.nucleos} núcleos`, `of ${equipo.hilos} threads · ${equipo.nucleos} cores`)
                : t(`de ${equipo.hilos} núcleos`, `of ${equipo.hilos} cores`)}</span>
            </div>
            {c.cpus > equipo.nucleos && <p>{t(`Con más de ${equipo.nucleos}, la cápsula gana poco y le deja menos a tu computadora.`, `Above ${equipo.nucleos}, the capsule gains little and leaves less for your computer.`)}</p>}
          </Campo>
          <Campo nombre="RAM">
            <div class="fila">
              <Deslizador valor={Math.round(c.memoriaMB / 1024)} minimo={minimaGB} maximo={maximaGB} paso={1} etiqueta="RAM" texto={formato.memoria(c.memoriaMB)} alCambiar={(x) => cambiar({ memoriaMB: x * 1024 })} />
              <output class="cifras">{formato.memoria(c.memoriaMB)}</output>
            </div>
            {c.memoriaMB > equipo.memoriaMB * 0.6 && <p>{t(`Tu computadora tiene ${formato.memoria(Math.round(equipo.memoriaMB / 1024) * 1024)}: deja suficiente para ella.`, `Your computer has ${formato.memoria(Math.round(equipo.memoriaMB / 1024) * 1024)}: leave enough for it.`)}</p>}
          </Campo>
          <Campo nombre={t("Disco", "Disk")} para={nueva ? "disco" : undefined}>
            {nueva ? (
              <>
                <div class="fila">
                  <input id="disco" name="disco" type="text" inputMode="numeric" autocomplete="off" class="numero" value={disco} aria-invalid={!discoBien} aria-describedby="ayuda-disco" onInput={(e) => escribirDisco(e.currentTarget.value)}
                    onKeyDown={(e) => {
                      if (e.key !== "ArrowUp" && e.key !== "ArrowDown") return;
                      e.preventDefault();
                      escribirDisco(String(Math.min(4096, Math.max(minimo, c.discoGB + (e.key === "ArrowUp" ? 1 : -1)))));
                    }} />
                  <span>GB</span>
                  <span>{t("Crece conforme lo llenas.", "Grows as you fill it.")}</span>
                </div>
                <p id="ayuda-disco" class="malo" hidden={discoBien}>{t(`Escribe un número entero entre ${minimo} y 4096.`, `Type a whole number between ${minimo} and 4096.`)}</p>
              </>
            ) : (
              <p>{original.usoDisco > 1e6
                ? t(`Hasta ${c.discoGB} GB. Hoy ocupa ${formato.bytes(original.usoDisco)} y crece conforme lo llenas; el máximo se elige al crearla.`, `Up to ${c.discoGB} GB. It takes ${formato.bytes(original.usoDisco)} today and grows as you fill it; the maximum is chosen at creation.`)
                : t(`Hasta ${c.discoGB} GB. Crece conforme lo llenas; el máximo se elige al crearla.`, `Up to ${c.discoGB} GB. It grows as you fill it; the maximum is chosen at creation.`)}</p>
            )}
          </Campo>
          <Campo nombre={t("Dónde se guarda", "Stored on")}>
            {nueva ? (
              <>
                <div class="fila entre">
                  <span class="recortada" title={destino ?? undefined}>{destino ?? t("En esta computadora", "On this computer")}{revision?.libres != null && ` · ${formato.bytes(revision.libres)} ${t("libres", "free")}`}</span>
                  <span class="fila">
                    <Boton alPulsar={() => void elegir("elegirDestino", setDestino)}>{t("Elegir disco…", "Choose disk…")}</Boton>
                    {destino && <Boton alPulsar={() => setDestino(null)}>{t("Aquí", "Here")}</Boton>}
                  </span>
                </div>
                {revision?.avisos.map((x) => <p key={x}>{x}</p>)}
                {revision?.error && <p class="malo">{revision.error}</p>}
              </>
            ) : <p class="recortada" title={original.ruta}>{original.externa ? t(`En «${original.lugar}»`, `On “${original.lugar}”`) : t("En esta computadora", "On this computer")}</p>}
          </Campo>
          <Campo nombre="ISO">
            <div class="fila entre">
              <span class="recortada" title={c.rutaISO ?? undefined}>{c.rutaISO ? nombreDe(c.rutaISO) : t("Ninguna", "None")}</span>
              <span class="fila">
                <Boton alPulsar={() => void elegir("elegirISO", (rutaISO) => cambiar({ rutaISO }))}>{t("Elegir…", "Choose…")}</Boton>
                {c.rutaISO && <Boton alPulsar={() => cambiar({ rutaISO: null, isoPrimero: false })}>{t("Quitar", "Remove")}</Boton>}
              </span>
            </div>
            <p>{windows
              ? <>{t("Usa la ISO de Windows 11 para dispositivos x64 que publica Microsoft.", "Use the Windows 11 ISO for x64 devices that Microsoft publishes.")}{" "}
                  <Enlace url="https://www.microsoft.com/software-download/windows11">{t("Abrir la página", "Open the page")}</Enlace></>
              : t("Sirve la ISO de cualquier Linux para x86_64 (amd64) que arranque con UEFI, como Ubuntu, Fedora o Linux Mint.", "Any Linux ISO for x86_64 (amd64) that boots with UEFI works, like Ubuntu, Fedora or Linux Mint.")}</p>
            {!windows && !c.rutaISO && <DescargaLinux capsula={nueva ? null : c.id} destacado={false} alUsar={(rutaISO) => cambiar({ rutaISO })} />}
          </Campo>
          <Campo nombre={t("Carpeta compartida", "Shared folder")}>
            <div class="fila entre">
              <span class="recortada" title={c.rutaCompartida ?? undefined}>{c.rutaCompartida ?? t("Ninguna", "None")}</span>
              <span class="fila">
                <Boton alPulsar={() => void elegir("elegirCarpeta", (rutaCompartida) => cambiar({ rutaCompartida }))}>{t("Elegir…", "Choose…")}</Boton>
                {c.rutaCompartida && <Boton alPulsar={() => cambiar({ rutaCompartida: null })}>{t("Quitar", "Remove")}</Boton>}
              </span>
            </div>
            {c.rutaCompartida && (
              <>
                <Palanca encendida={c.compartidaSoloLectura} alCambiar={(compartidaSoloLectura) => cambiar({ compartidaSoloLectura })}>{t("Solo lectura para la cápsula", "Read-only for the capsule")}</Palanca>
                <AvisoCarpetaAmplia ruta={c.rutaCompartida} soloLectura={c.compartidaSoloLectura} />
              </>
            )}
          </Campo>
          <Campo nombre={t("Pantalla", "Display")}>
            <Eleccion valor={resolucion} etiqueta={t("Resolución al arrancar", "Resolution at startup")}
              opciones={[...new Set([...resoluciones, resolucion])].map((x) => [x, x])}
              alCambiar={(x) => {
                const [anchoPantalla, altoPantalla] = x.split("×").map(Number) as [number, number];
                cambiar({ anchoPantalla, altoPantalla });
              }} />
            <Palanca encendida={c.pantallaAdaptable} alCambiar={(pantallaAdaptable) => cambiar({ pantallaAdaptable })}
              ayuda={t("Encendida, la cápsula cambia de resolución con la ventana y con la pantalla completa. Apagada, usa la de arriba, estirada.", "On, the capsule changes resolution with the window and with full screen. Off, it uses the one above, stretched.")}>
              {t("Ajustar la resolución al tamaño de la ventana", "Match the resolution to the window size")}</Palanca>
            {windows && <p>{t("Para cambiar de resolución, Windows necesita los controladores virtio-win.", "To change resolution, Windows needs the virtio-win drivers.")}</p>}
            {plataforma === "linux" && !windows && (
              <>
                <Palanca encendida={c.aceleracion3D} alCambiar={(aceleracion3D) => cambiar({ aceleracion3D })}>{t("Aceleración 3D con tu tarjeta de video (experimental)", "3D acceleration with your graphics card (experimental)")}</Palanca>
                {c.aceleracion3D && <p>{t("Usa VirGL. Con ella, la cápsula no se puede suspender.", "It uses VirGL. With it, the capsule can't be suspended.")}</p>}
              </>
            )}
          </Campo>
          <Campo nombre={t("Integración", "Integration")}>
            <Integracion config={c} alCambiar={cambiar} />
          </Campo>
        </div>
        {original?.suspendida && <p class="malo">{t("Esta cápsula está suspendida. Si cambias CPU, RAM, ISO, pantalla, sonido o portapapeles, el estado guardado se descarta y arrancará desde cero.",
          "This capsule is suspended. Changing CPU, RAM, ISO, display, sound or clipboard discards the saved state and it will boot fresh.")}</p>}
        <footer class="fila fin">
          <Boton alPulsar={cerrar}>{t("Cancelar", "Cancel")}</Boton>
          <button type="submit" class="boton principal" disabled={trabajando !== null}>{nueva ? t("Crear cápsula", "Create capsule") : t("Guardar cambios", "Save changes")}</button>
        </footer>
      </form>
    </Hoja>
  );
}

function Campo(p: { nombre: string; para?: string | undefined; children: ComponentChildren }) {
  return (
    <div class="campo">
      {p.para ? <label for={p.para}>{p.nombre}</label> : <span class="nombre-campo">{p.nombre}</span>}
      <div>{p.children}</div>
    </div>
  );
}

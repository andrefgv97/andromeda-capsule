import { Hoja } from "../componentes/Hoja.tsx";
import { Boton, Comando, Rotulo, Tornillos } from "../componentes/Instrumentos.tsx";
import { Parche } from "../componentes/Parche.tsx";
import { fijar, t, useEstado } from "../estado.ts";

interface Paso {
  titulo: string;
  texto: string;
  comando?: string;
}

/** Manual de vuelo: de la ISO a una cápsula en órbita. */
export function Manual() {
  const { plataforma } = useEstado();
  const windows = plataforma === "win32";
  const cerrar = () => fijar({ hoja: null });
  const pasos: Paso[] = [
    {
      titulo: t("Consigue la imagen del sistema", "Get the system image"),
      texto: t("Descarga la ISO de la distribución que quieras, para x86_64 (amd64). Andromeda Linux la descarga la app: en la lista de prevuelo de una cápsula sin ISO, pulsa Descargar Andromeda Linux; se revisa y se conecta sola.",
        "Download the ISO of the distribution you want, for x86_64 (amd64). The app downloads Andromeda Linux for you: in the pre-flight checklist of a capsule without an ISO, press Download Andromeda Linux; it gets checked and attaches itself."),
    },
    {
      titulo: t("Prepara la cápsula", "Prepare the capsule"),
      texto: t("Pulsa Nueva cápsula: ponle nombre, elige procesadores, RAM y disco, y conecta la ISO. El disco crece conforme lo llenas: 64 GB no ocupan 64 GB desde el primer día.",
        "Press New capsule: give it a name, choose processors, RAM and disk, and attach the ISO. The disk grows as you fill it: 64 GB don't take 64 GB on day one."),
    },
    {
      titulo: t("Lanza e instala", "Launch and install"),
      texto: t("Pulsa Lanzar. El instalador aparece en la pantalla de la cápsula; instala Linux como en cualquier PC. Haz clic dentro de la pantalla para escribir en ella. Cuando termine y reinicie, la cápsula arranca de su disco; ya puedes quitar la ISO.",
        "Press Launch. The installer shows up on the capsule's screen; install Linux as on any PC. Click inside the screen to type into it. When it finishes and restarts, the capsule boots from its disk; you can remove the ISO then."),
    },
    {
      titulo: t("Teclado y pantalla completa", "Keyboard and full screen"),
      texto: t("La pantalla de la cápsula recibe todo lo que tecleas; para regresar el teclado a la app, aprieta y suelta Ctrl + Alt. El botón Teclas le manda Ctrl + Alt + Supr y otras combinaciones que tu computadora se queda para ella. A pantalla completa, la cápsula recibe también Alt + Tab y la tecla Windows; para salir, lleva el puntero al borde de arriba o deja Esc apretada.",
        "The capsule's screen gets everything you type; to give the keyboard back to the app, press and release Ctrl + Alt. The Keys button sends it Ctrl + Alt + Del and other combinations your computer keeps for itself. In full screen, the capsule also gets Alt + Tab and the Windows key; to exit, move the pointer to the top edge or hold Esc."),
    },
    {
      titulo: t("Copia y pega entre los dos", "Copy and paste between both"),
      texto: t("El portapapeles compartido usa spice-vdagent, que muchas distribuciones ya traen. Si la tuya no, en Ubuntu y Debian se instala con:", "The shared clipboard uses spice-vdagent, which many distributions already include. If yours doesn't, on Ubuntu and Debian install it with:"),
      comando: "sudo apt install spice-vdagent",
    },
    {
      titulo: t("Pasa archivos por la esclusa", "Move files through the airlock"),
      texto: t("Suelta archivos sobre la pantalla de la cápsula y caen en su esclusa. Dentro de la cápsula, abre en el navegador la dirección que muestra el panel de la esclusa: ahí bajas lo que mandaste, y lo que subas llega a la bandeja de la app, de donde lo arrastras a tu escritorio. La carpeta compartida aparece en la misma dirección.",
        "Drop files on the capsule's screen and they land in its airlock. Inside the capsule, open the address shown in the airlock panel in its browser: there you download what you sent, and whatever you upload lands in the app's tray, from where you drag it to your desktop. The shared folder shows up at the same address."),
    },
    windows
      ? {
          titulo: t("Oxígeno: la RAM que usa", "Oxygen: the RAM it uses"),
          texto: t("La aguja marca cuánta RAM usa el sistema de la cápsula. Mientras está en órbita, tu computadora le aparta la que le asignaste; al apagarla, regresa toda.", "The needle shows how much RAM the capsule's system uses. While it's in orbit, your computer sets aside what you assigned; when you shut it down, it all comes back."),
        }
      : {
          titulo: t("Oxígeno: la RAM que prestas", "Oxygen: the RAM you lend"),
          texto: t("La aguja marca cuánta RAM puede usar la cápsula. Con la válvula automática, cuando a tu computadora le falta memoria la cápsula devuelve una cuarta parte, y la mitad si casi se acaba; nunca baja de 1 GB.", "The needle shows how much RAM the capsule can use. With the automatic valve, when your computer runs short of memory the capsule gives back a quarter, and half if it's almost gone; it never drops below 1 GB."),
        },
    {
      titulo: t("Suspende y continúa", "Suspend and continue"),
      texto: windows
        ? t("Por ahora, suspender solo funciona cuando la computadora corre Linux: QEMU todavía no sabe guardar la memoria de una cápsula en Windows. Pausa sí funciona, mientras la app esté abierta.", "For now, suspending only works when the computer runs Linux: QEMU can't save a capsule's memory on Windows yet. Hold does work, as long as the app stays open.")
        : t("Suspender guarda la memoria de la cápsula y la apaga; al lanzarla otra vez continúa donde estaba. No funciona con la aceleración 3D encendida.", "Suspend saves the capsule's memory and powers it off; launch it again to continue where it was. It doesn't work with 3D acceleration on."),
    },
    {
      titulo: t("Toma instantáneas", "Take snapshots"),
      texto: t("Con la cápsula apagada, toma una instantánea antes de experimentar. Si algo se rompe, vuelves a ella en segundos.", "With the capsule shut down, take a snapshot before experimenting. If something breaks, you go back to it in seconds."),
    },
    {
      titulo: t("Trae tus cápsulas de Mac", "Bring your Mac capsules"),
      texto: t("En la Mac, usa Exportar copia… y pasa la carpeta .capsula a esta computadora. Aquí, Importar cápsula… hace una copia con el disco convertido. Solo sirven las que se hicieron en un Mac con Intel.", "On the Mac, use Export a copy… and move the .capsula folder to this computer. Here, Import capsule… makes a copy with the disk converted. Only those made on an Intel Mac work."),
    },
    {
      titulo: t("Si algo se traba", "If something gets stuck"),
      texto: t("Si Linux se queda quieto al arrancar, haz clic en su pantalla y pulsa Entrar: Fedora y las distribuciones que salen de ella, como Andromeda Linux, a veces esperan una tecla sin decirlo. Apagar le pide a la cápsula que se apague sola. Si no responde, levanta la tapa de Abortar y púlsalo: corta la corriente de la cápsula.",
        "If Linux stands still while booting, click its screen and press Enter: Fedora and the distributions built on it, like Andromeda Linux, sometimes wait for a key without saying so. Shut down asks the capsule to power itself off. If it doesn't respond, lift the Abort cover and press it: it cuts the capsule's power."),
    },
  ];
  return (
    <Hoja clase="manual" etiqueta={t("Manual de vuelo", "Flight manual")} alCerrar={cerrar}>
      <Tornillos />
      <header>
        <Parche nombre="Andromeda" tamano={96} />
        <div>
          <Rotulo>{t("Manual de vuelo", "Flight manual")}</Rotulo>
          <h1 class="titulo grande">{t("Primeros pasos", "Getting started")}</h1>
        </div>
      </header>
      <ol class="recorrido" tabIndex={0}>
        {pasos.map((x) => (
          <li key={x.titulo}>
            <h3>{x.titulo}</h3>
            <p>{x.texto}</p>
            {x.comando && <Comando texto={x.comando} />}
          </li>
        ))}
      </ol>
      <footer class="fila fin"><Boton tono="principal" alPulsar={cerrar}>{t("Listo", "Done")}</Boton></footer>
    </Hoja>
  );
}

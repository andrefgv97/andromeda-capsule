import SwiftUI
import AppKit

/// Manual de vuelo: de la ISO a una cápsula en órbita.
struct VistaTutorial: View {
    @EnvironmentObject var ajustes: Ajustes
    @Environment(\.dismiss) private var cerrar

    struct Paso {
        let titulo: String
        let texto: String
        let comando: String?
    }

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                ParcheMision(nombre: "Andromeda", tamano: 96)
                VStack(alignment: .leading, spacing: 4) {
                    Rotulo(texto: a.t("Manual de vuelo", "Flight manual"))
                    Text(a.t("Primeros pasos", "Getting started"))
                        .font(tema.titulo(44))
                        .foregroundStyle(tema.texto)
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(pasos.enumerated()), id: \.offset) { indice, paso in
                        PasoTutorial(numero: indice + 1, paso: paso)
                    }
                }
                .padding(24)
            }
            HStack {
                Spacer()
                Button(a.t("Listo", "Done")) { cerrar() }
                    .buttonStyle(EstiloBotonConsola(tono: .principal))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(20)
        }
        .frame(width: 700, height: 740)
        .background(
            ZStack {
                tema.fondo
                tema.panel.opacity(0.92)
                LinearGradient(
                    colors: [Color.white.opacity(tema.oscuro ? 0.07 : 0.30), Color.black.opacity(tema.oscuro ? 0.20 : 0.04)],
                    startPoint: .top, endPoint: .bottom)
                TexturaGrano(opacidad: tema.oscuro ? 0.14 : 0.08)
            }
        )
        .preferredColorScheme(tema.oscuro ? .dark : .light)
    }

    private var pasos: [Paso] {
        let a = ajustes
        return [
            Paso(titulo: a.t("Consigue la imagen del sistema", "Get the system image"),
                 texto: a.t("Descarga la ISO de la distribución que quieras. En un Mac con Apple Silicon tiene que ser ARM64 (aarch64); en un Mac con Intel, x86_64 (amd64). Ubuntu Desktop y Fedora Workstation funcionan bien. Andromeda Linux la descarga la app: en la lista de prevuelo de una cápsula sin ISO (o en el formulario), pulsa Descargar Andromeda Linux; se baja en partes, se revisa y se conecta sola.",
                            "Download the ISO of the distribution you want. On an Apple Silicon Mac it must be ARM64 (aarch64); on an Intel Mac, x86_64 (amd64). Ubuntu Desktop and Fedora Workstation work well. The app downloads Andromeda Linux for you: in the pre-flight checklist of a capsule without an ISO (or in the form), press Download Andromeda Linux; it comes down in parts, gets checked and attaches itself."),
                 comando: nil),
            Paso(titulo: a.t("Prepara la cápsula", "Prepare the capsule"),
                 texto: a.t("Pulsa Nueva cápsula: ponle nombre, elige procesadores, RAM y disco, y conecta la ISO. El tamaño del disco se escribe en GB, con la cantidad exacta que quieras, y crece conforme lo llenas: 64 GB no ocupan 64 GB desde el primer día. En un Mac Intel conviene no pasar de sus núcleos de verdad: los demás son hilos compartidos.",
                            "Press New capsule: give it a name, choose processors, RAM and disk, and attach the ISO. You type the disk size in GB, the exact amount you want, and it grows as you fill it: 64 GB don't take 64 GB on day one. On an Intel Mac it's best not to go past its real cores: the rest are shared threads."),
                 comando: nil),
            Paso(titulo: a.t("Lanza e instala", "Launch and install"),
                 texto: a.t("Pulsa Lanzar. El instalador aparece en la pantalla de la cápsula; instala Linux como en cualquier PC. Haz clic dentro de la pantalla para escribir en ella.",
                            "Press Launch. The installer shows up on the capsule's screen; install Linux as on any PC. Click inside the screen to type into it."),
                 comando: nil),
            Paso(titulo: a.t("Quita la ISO", "Remove the ISO"),
                 texto: a.t("Al terminar la instalación, apaga la cápsula y pulsa Quitar ISO en la lista de prevuelo para que arranque desde su disco.",
                            "When the installation is done, shut the capsule down and press Remove ISO in the pre-flight checklist so it boots from its disk."),
                 comando: nil),
            Paso(titulo: a.t("Linux a pantalla completa", "Linux in full screen"),
                 texto: a.t("Con la cápsula en órbita, pulsa Pantalla completa (o el botón verde de la ventana): Linux ocupa toda la pantalla, sin la consola alrededor. Para salir, lleva el cursor al borde de arriba y pulsa Salir de pantalla completa. Si Linux se ve diminuto o va lento, apaga «Ajustar la resolución al tamaño de la ventana» en Editar ajustes.",
                            "With the capsule in orbit, press Full screen (or the window's green button): Linux fills the whole screen, with no console around it. To exit, move the pointer to the top edge and press Exit full screen. If Linux looks tiny or runs slowly, turn off “Match the resolution to the window size” in Edit settings."),
                 comando: nil),
            Paso(titulo: a.t("Teclas de función en la Touch Bar", "Function keys on the Touch Bar"),
                 texto: a.t("En una MacBook con Touch Bar, haz clic dentro de Linux: la Touch Bar muestra F1 a F12 y cada una llega a Linux. Si tienes apretada ⌥ o ⌃ en el teclado, llegan juntas (⌥ + F4 es Alt + F4). Para que macOS no se quede con F11, deja encendido «Mandar a Linux los atajos del sistema».",
                            "On a MacBook with a Touch Bar, click inside Linux: the Touch Bar shows F1 to F12 and each one reaches Linux. If you hold ⌥ or ⌃ on the keyboard, they arrive together (⌥ + F4 is Alt + F4). So macOS doesn't keep F11, leave “Send system shortcuts to Linux” on."),
                 comando: nil),
            Paso(titulo: a.t("Comparte una carpeta", "Share a folder"),
                 texto: a.t("Elige una carpeta de tu Mac en la lista de prevuelo; mejor una carpeta concreta que todo el disco. Dentro de Linux, móntala con este comando:",
                            "Choose a folder from your Mac in the pre-flight checklist; a specific folder is better than the whole disk. Inside Linux, mount it with this command:"),
                 comando: ComandoMontaje.comando),
            Paso(titulo: a.t("Copia y pega entre los dos", "Copy and paste between both"),
                 texto: a.t("El portapapeles compartido usa spice-vdagent. Ubuntu Desktop ya lo trae; en Fedora instálalo con:",
                            "The shared clipboard uses spice-vdagent. Ubuntu Desktop already includes it; on Fedora install it with:"),
                 comando: "sudo dnf install spice-vdagent"),
            Paso(titulo: a.t("Arrastra archivos entre los dos", "Drag files between both"),
                 texto: a.t("Cada cápsula tiene una esclusa de carga. Suelta archivos del Finder sobre la pantalla de la cápsula y aparecen en Linux, en la carpeta Esclusa. Lo que Linux guarde en esa carpeta llega a la bandeja Esclusa de la app, y de ahí lo arrastras al Finder. La primera vez, pega esto en la Terminal de Linux:",
                            "Every capsule has a cargo airlock. Drop files from the Finder onto the capsule's screen and they show up in Linux, in the Esclusa folder. Whatever Linux saves in that folder lands in the app's airlock tray, and from there you drag it to the Finder. The first time, paste this into the Linux Terminal:"),
                 comando: Esclusa.comandoLinux),
            Paso(titulo: a.t("Oxígeno: la RAM que prestas", "Oxygen: the RAM you lend"),
                 texto: a.t("La aguja marca cuánta RAM usa la cápsula como máximo. Con la válvula automática, cuando a tu Mac le falta memoria la cápsula devuelve una cuarta parte, y la mitad si la falta es crítica; nunca baja de 1 GB. Necesita el controlador virtio_balloon, que ya viene en Ubuntu y Fedora.",
                            "The needle shows the most RAM the capsule can use. With the automatic valve, when your Mac runs short of memory the capsule gives back a quarter, and half if it's critical; it never drops below 1 GB. It needs the virtio_balloon driver, already included in Ubuntu and Fedora."),
                 comando: nil),
            Paso(titulo: a.t("Suspende y continúa", "Suspend and continue"),
                 texto: a.t("Suspender guarda la memoria de la cápsula y la apaga; al lanzarla otra vez continúa donde estaba. Con Linux solo existe en Mac con Apple Silicon (macOS no lo permite en Mac con Intel) y no está disponible con la ISO conectada. Windows, en cambio, se suspende en Mac con Intel si la cápsula se creó con «Poder suspender» (disco SATA).",
                            "Suspend saves the capsule's memory and powers it off; launch it again to continue where it was. With Linux it only exists on Apple silicon Macs (macOS doesn't allow it on Intel Macs) and isn't available while the ISO is attached. Windows, on the other hand, can be suspended on Intel Macs if the capsule was created with “Allow suspending Windows” (SATA disk)."),
                 comando: nil),
            Paso(titulo: a.t("Toma instantáneas", "Take snapshots"),
                 texto: a.t("Con la cápsula apagada, toma una instantánea antes de experimentar. Si algo se rompe, vuelves a ella en segundos y sin ocupar espacio extra hasta que algo cambia.",
                            "With the capsule shut down, take a snapshot before experimenting. If something breaks, you go back to it in seconds, using no extra space until something changes."),
                 comando: nil),
            Paso(titulo: a.t("Duplica una cápsula", "Duplicate a capsule"),
                 texto: a.t("En el hangar, Duplicar hace otra cápsula igual junto a la original, con su propia dirección de red. En APFS es al instante y no ocupa espacio extra hasta que algo cambia. Las instantáneas no se copian.",
                            "In the hangar, Duplicate makes another identical capsule next to the original, with its own network address. On APFS it's instant and takes no extra space until something changes. Snapshots aren't copied."),
                 comando: nil),
            Paso(titulo: a.t("Guárdala en un disco externo", "Keep it on an external disk"),
                 texto: a.t("Al crear una cápsula, en «Dónde se guarda» elige tu disco externo y correrá desde ahí sin ocupar espacio en tu Mac. Conviene que el disco tenga formato APFS. No lo desconectes mientras la cápsula esté en órbita; si no está conectado, la cápsula aparece como «Disco desconectado» hasta que lo conectes.",
                            "When you create a capsule, choose your external disk under “Stored on” and it will run from there without taking space on your Mac. An APFS-formatted disk works best. Don't disconnect it while the capsule is in orbit; if it isn't connected, the capsule shows up as “Disk disconnected” until you plug it in."),
                 comando: nil),
            Paso(titulo: a.t("Se actualiza sola", "It updates itself"),
                 texto: a.t("Andromeda Capsule busca versiones nuevas en GitHub, las descarga, revisa que lleguen completas y se instala sola cuando cierras la app, o al momento con Reiniciar y actualizar. Lo controlas en Cabina → Actualizar sola, y también con Andromeda Capsule → Buscar actualizaciones….",
                            "Andromeda Capsule checks GitHub for new versions, downloads them, verifies they arrived intact and installs itself when you quit the app, or right away with Restart and update. You control it in Cockpit → Update automatically, and also with Andromeda Capsule → Check for Updates…."),
                 comando: nil),
            Paso(titulo: a.t("Motor GPU (experimental)", "GPU engine (experimental)"),
                 texto: a.t("En una Mac con Apple Silicon, Lanzar con GPU arranca la cápsula con libkrun, en su propia ventana, con una tarjeta de video que puede usar la GPU de la Mac. Antes de la primera vez, con Linux instalado, pega en su Terminal el comando de Preparar Linux (en la barra de mandos) y apágalo. Tiene red, portapapeles, la carpeta compartida y la esclusa (suelta archivos sobre su ventana); por ahora no tiene sonido. Para la aceleración 3D, en Fedora sigue los pasos 6 y 7 de Preparar Linux. Para que Lanzar lo use siempre en una cápsula, elige GPU en Editar ajustes → Motor; Motor normal la lanza con el de Apple esa vez.",
                            "On an Apple silicon Mac, Launch with GPU boots the capsule with libkrun, in its own window, with a video card that can use the Mac's GPU. Before the first time, with Linux installed, paste the Prepare Linux command (in the command bar) into its Terminal and shut it down. It has network, clipboard, the shared folder and the airlock (drop files on its window); for now it has no sound. For 3D acceleration, on Fedora follow steps 6 and 7 of Prepare Linux. To make Launch always use it for a capsule, choose GPU in Edit settings → Engine; Normal engine launches it on Apple's engine that time."),
                 comando: nil),
            Paso(titulo: a.t("Windows 11", "Windows 11"),
                 texto: a.t("En una Mac con Intel y macOS 15 o más nuevo, al crear una cápsula elige Windows 11 en «Sistema». Descarga de Microsoft la ISO de Windows 11 para dispositivos x64 y conéctala. La primera vez que la lances, la app te pide descargar QEMU (una sola vez). Windows se abre en su propia ventana: la app aprieta la tecla de «Press any key to boot from CD or DVD» por ti. Trae red, sonido, USB y un TPM 2.0; con virtio-win-guest-tools también copia y pega texto con la Mac, y una carpeta de la Mac se conecta por la red (la lista de prevuelo te guía); su carpeta Esclusa (Z:\\Esclusa) hace de esclusa: suelta archivos en la bandeja de la app. En una Mac con Apple Silicon y macOS 15, la misma opción crea una cápsula de Windows 11 para ARM (experimental): usa la ISO Arm64 y descarga los controladores antes de instalar, porque la red necesita NetKVM para ARM64.",
                            "On an Intel Mac with macOS 15 or newer, choose Windows 11 under “System” when you create a capsule. Download the Windows 11 ISO for x64 devices from Microsoft and attach it. The first time you launch it, the app asks you to download QEMU (just once). Windows opens in its own window: the app presses the key for “Press any key to boot from CD or DVD” for you. It has network, sound, USB and a TPM 2.0; with virtio-win-guest-tools it also copies and pastes text with the Mac, and a Mac folder connects over the network (the pre-flight checklist guides you); its Esclusa folder (Z:\\Esclusa) works as the airlock: drop files on the app's tray. On an Apple silicon Mac with macOS 15, the same option creates a capsule of Windows 11 for ARM (experimental): use the Arm64 ISO and download the drivers before installing, because networking needs NetKVM for ARM64."),
                 comando: nil),
            Paso(titulo: a.t("Controladores y Touch Bar en Windows", "Drivers and Touch Bar in Windows"),
                 texto: a.t("En la lista de prevuelo, Descargar controladores baja los de virtio-win y los conecta como un segundo CD. Dentro de Windows, abre esa unidad y ejecuta virtio-win-guest-tools: después podrás cambiar la resolución y copiar y pegar texto con la Mac. En una MacBook con Touch Bar, enciende «F1–F12 en la Touch Bar mientras usas Windows».",
                            "In the pre-flight checklist, Download drivers gets the virtio-win drivers and attaches them as a second CD. Inside Windows, open that drive and run virtio-win-guest-tools: then you can change the resolution and copy and paste text with the Mac. On a MacBook with a Touch Bar, turn on “F1–F12 on the Touch Bar while using Windows”."),
                 comando: nil),
            Paso(titulo: a.t("Si algo se traba", "If something gets stuck"),
                 texto: a.t("Si Linux se queda quieto al arrancar, haz clic en su pantalla y pulsa Entrar: Fedora y las distribuciones que salen de ella, como Andromeda Linux, a veces esperan una tecla sin decirlo. Apagar le pide a Linux que se apague solo. Si Linux no responde, levanta la tapa de ABORTAR y púlsalo: corta la corriente de la cápsula.",
                            "If Linux stands still while booting, click its screen and press Enter: Fedora and the distributions built on it, like Andromeda Linux, sometimes wait for a key without saying so. Shut down asks Linux to power itself off. If Linux doesn't respond, lift the ABORT cover and press it: it cuts the capsule's power."),
                 comando: nil)
        ]
    }
}

struct PasoTutorial: View {
    @EnvironmentObject var ajustes: Ajustes
    let numero: Int
    let paso: VistaTutorial.Paso
    @State private var copiado = false

    var body: some View {
        let a = ajustes
        let tema = a.tema
        HStack(alignment: .top, spacing: 14) {
            Text("\(numero)")
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(tema.textoSobreAcento)
                .frame(width: 30, height: 30)
                .background(Circle().fill(tema.acento))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.4), lineWidth: 1))
                .shadow(color: tema.acento.opacity(0.5), radius: 4)
            VStack(alignment: .leading, spacing: 6) {
                Text(paso.titulo)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tema.texto)
                Text(paso.texto)
                    .font(.system(size: 14))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                if let comando = paso.comando {
                    HStack(alignment: .top, spacing: 8) {
                        Text(comando)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(tema.lectura)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button(copiado ? a.t("Copiado", "Copied") : a.t("Copiar", "Copy")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(comando, forType: .string)
                            copiado = true
                        }
                        .buttonStyle(EstiloBotonConsola(tono: .normal))
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.4)))
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.15)))
    }
}

import SwiftUI
import AppKit

// MARK: - En tierra: el paquete QEMU

/// En la lista de prevuelo de una cápsula de Windows: si QEMU ya está en esta Mac, o el botón para descargarlo.
struct EstadoPaqueteQEMU: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject private var motor = MotorQEMU.compartido

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 8) {
            switch motor.paquete {
            case .listo:
                Text(a.t("QEMU está listo en esta Mac. Cada vez que lances la cápsula, Windows se abre en su propia ventana.",
                         "QEMU is ready on this Mac. Every time you launch the capsule, Windows opens in its own window."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
            case .faltaDescargar:
                Text(motor.hayPaqueteAnterior
                     ? a.t("Esta versión de la app usa un QEMU nuevo. Descárgalo otra vez (\(textoTamano)); el anterior se borra.",
                           "This version of the app uses a new QEMU. Download it again (\(textoTamano)); the old one is deleted.")
                     : a.t("Windows corre con QEMU, que no viene dentro de la app. Se descarga una sola vez (\(textoTamano)), se revisa y queda guardado en esta Mac.",
                           "Windows runs on QEMU, which doesn't come inside the app. It downloads once (\(textoTamano)), gets checked and stays on this Mac."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                Button(a.t("Descargar QEMU", "Download QEMU")) {
                    motor.descargar()
                }
                .buttonStyle(EstiloBotonConsola(tono: .principal))
            case .descargando(let fraccion):
                ProgressView(value: fraccion)
                    .tint(tema.acento)
                HStack(spacing: 10) {
                    Text(a.t("Descargando QEMU… \(Int(fraccion * 100)) %", "Downloading QEMU… \(Int(fraccion * 100))%"))
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(tema.texto)
                    Spacer(minLength: 8)
                    Button(a.t("Cancelar", "Cancel")) {
                        motor.cancelarDescarga()
                    }
                    .buttonStyle(EstiloBotonConsola(tono: .normal))
                }
            case .instalando:
                ProgressView()
                    .controlSize(.small)
                Text(a.t("Revisando la descarga…", "Checking the download…"))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
            case .falla(let mensaje):
                Text(mensaje)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tema.peligro)
                    .fixedSize(horizontal: false, vertical: true)
                Button(a.t("Intentar otra vez", "Try again")) {
                    motor.descargar()
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
            case .noDisponible:
                Text(MotorQEMU.existeEnEstaMac
                     ? a.t("Esta copia de la app no trae los datos del paquete QEMU (se compiló a mano). Las que publica GitHub sí.",
                           "This copy of the app doesn't carry the QEMU package details (it was built by hand). The ones GitHub publishes do.")
                     : MotorQEMU.textoRequisito(a))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var textoTamano: String {
        let tamano = motor.textoTamano
        return tamano.isEmpty ? ajustes.t("unas decenas de MB", "a few dozen MB") : tamano
    }
}

/// Lo que trae (y lo que no) una cápsula de Windows con QEMU, para que nadie lo descubra a la mala.
struct NotaWindows: View {
    @EnvironmentObject var ajustes: Ajustes
    var arm = false

    var body: some View {
        let a = ajustes
        Text(arm
             ? a.t("Windows 11 para ARM (experimental) usa aquí lo que trae de fábrica: disco NVMe, teclado, tableta y sonido USB, la pantalla del firmware (a baja resolución) y un TPM 2.0. La red necesita el controlador NetKVM para ARM64 de virtio-win: conecta el disco de controladores antes de instalar. Para más resolución, pulsa Esc al arrancar y ve a Device Manager → OVMF Platform Configuration. Copiar y pegar necesita un agente SPICE para ARM64, que virtio-win no trae. La carpeta compartida y la esclusa van por la red, con «Compartir archivos» de macOS. Todavía no se puede suspender.",
                   "Windows 11 for ARM (experimental) uses what it ships with here: NVMe disk, USB keyboard, tablet and sound, the firmware's display (at a low resolution) and a TPM 2.0. Networking needs virtio-win's NetKVM driver for ARM64: attach the driver disk before installing. For a higher resolution, press Esc at startup and go to Device Manager → OVMF Platform Configuration. Copy and paste needs a SPICE agent for ARM64, which virtio-win doesn't include. The shared folder and the airlock go over the network, with macOS File Sharing. It can't be suspended yet.")
             : a.t("Windows 11 usa aquí lo que trae de fábrica: disco NVMe, red, sonido, USB y un TPM 2.0. Con virtio-win-guest-tools (en el disco de controladores), además, cambia de resolución y copia y pega texto con la Mac. La carpeta compartida va por la red, con «Compartir archivos» de macOS, y dentro de ella está la esclusa. Las cápsulas con disco SATA se pueden suspender.",
                 "Windows 11 uses what it ships with here: NVMe disk, network, sound, USB and a TPM 2.0. With virtio-win-guest-tools (on the drivers disc) it can also change resolution and copy and paste text with the Mac. The shared folder goes over the network, with macOS File Sharing, and the airlock lives inside it. Capsules with a SATA disk can be suspended."))
            .font(.system(size: 12))
            .foregroundStyle(ajustes.tema.textoSuave)
            .fixedSize(horizontal: false, vertical: true)
            .notaConsola()
    }
}

/// En la lista de prevuelo de Windows: el disco de controladores virtio-win (descargarlo y conectarlo).
struct EstadoControladoresWindows: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject private var controladores = ControladoresWindows.compartido
    @Binding var conectado: Bool
    /// Windows para ARM: los controladores se instalan uno por uno (virtio-win-guest-tools es para x64).
    var arm = false

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 8) {
            switch controladores.estado {
            case .listo:
                Toggle(a.t("Conectar el disco de controladores", "Attach the driver disk"), isOn: $conectado)
                    .toggleStyle(EstiloPalanca())
                Text(conectado
                     ? (arm
                        ? a.t("Al instalar Windows para ARM, en «Conectémonos a una red» elige Instalar controlador → la unidad virtio-win → NetKVM → w11 → ARM64. Ya en Windows, el Administrador de dispositivos instala igual los demás (Actualizar controlador → Buscar en el equipo → la unidad virtio-win).",
                              "While installing Windows for ARM, at “Let's connect you to a network” choose Install driver → the virtio-win drive → NetKVM → w11 → ARM64. Once in Windows, Device Manager installs the rest the same way (Update driver → Browse my computer → the virtio-win drive).")
                        : a.t("En Windows, abre la unidad virtio-win en el Explorador de archivos y ejecuta virtio-win-guest-tools. Después, la resolución se cambia en Configuración → Sistema → Pantalla, y el texto se copia y pega con la Mac.",
                              "In Windows, open the virtio-win drive in File Explorer and run virtio-win-guest-tools. Then change the resolution in Settings → System → Display, and text copies and pastes with the Mac."))
                     : a.t("Desconectado: Windows no verá la unidad virtio-win. Los controladores que ya instalaste se quedan.",
                           "Disconnected: Windows won't see the virtio-win drive. Drivers you already installed stay."))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
            case .faltaDescargar:
                Text(a.t("Son los controladores de Fedora para Windows en máquinas virtuales: con ellos Windows puede cambiar de resolución y compartir el portapapeles. Se descargan una sola vez (\(textoTamano)), se revisan y se conectan como un segundo CD.",
                         "Fedora's drivers for Windows in virtual machines: with them Windows can change resolution and share the clipboard. They download once (\(textoTamano)), get checked and attach as a second CD."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                Button(a.t("Descargar controladores", "Download drivers")) {
                    controladores.descargar()
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
            case .descargando(let fraccion):
                ProgressView(value: fraccion)
                    .tint(tema.acento)
                HStack(spacing: 10) {
                    Text(a.t("Descargando controladores… \(Int(fraccion * 100)) %", "Downloading drivers… \(Int(fraccion * 100))%"))
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(tema.texto)
                    Spacer(minLength: 8)
                    Button(a.t("Cancelar", "Cancel")) {
                        controladores.cancelarDescarga()
                    }
                    .buttonStyle(EstiloBotonConsola(tono: .normal))
                }
            case .instalando:
                ProgressView()
                    .controlSize(.small)
                Text(a.t("Revisando la descarga…", "Checking the download…"))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
            case .falla(let mensaje):
                Text(mensaje)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tema.peligro)
                    .fixedSize(horizontal: false, vertical: true)
                Button(a.t("Intentar otra vez", "Try again")) {
                    controladores.descargar()
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
            case .noDisponible:
                Text(MotorQEMU.existeEnEstaMac
                     ? a.t("Esta copia de la app no trae los datos de los controladores (se compiló a mano). Las que publica GitHub sí.",
                           "This copy of the app doesn't carry the driver details (it was built by hand). The ones GitHub publishes do.")
                     : MotorQEMU.textoRequisito(a))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var textoTamano: String {
        let tamano = controladores.textoTamano
        return tamano.isEmpty ? ajustes.t("unos 700 MB", "about 700 MB") : tamano
    }
}

/// F1–F12 en la Touch Bar mientras se usa la ventana de Windows (el ajuste «Teclas de función» de macOS para esa app).
struct InterruptorTouchBarWindows: View {
    @EnvironmentObject var ajustes: Ajustes
    @State private var encendido = BarraTactil.conTeclasDeFuncion(MotorQEMU.identificadorVentana)

    var body: some View {
        Toggle(ajustes.t("F1–F12 en la Touch Bar mientras usas Windows", "F1–F12 on the Touch Bar while using Windows"),
               isOn: $encendido)
            .toggleStyle(EstiloPalanca())
            .help(ajustes.t("Es el ajuste «Teclas de función» de macOS (Teclado → Funciones rápidas de teclado) para la ventana de Windows.",
                            "It's macOS's “Function Keys” setting (Keyboard → Keyboard Shortcuts) for the Windows window."))
            .onChange(of: encendido) { _, valor in
                guard !ModoPrueba.activo else { return }
                BarraTactil.ponerTeclasDeFuncion(MotorQEMU.identificadorVentana, valor)
            }
    }
}

// MARK: - En órbita con QEMU

/// La barra de mandos mientras la cápsula corre en la ventana de QEMU.
struct MandosMotorQEMU: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var motor = MotorQEMU.compartido

    var body: some View {
        let a = ajustes
        let id = control.config.id
        Button(a.t("Ver ventana", "Show window")) {
            motor.traerAlFrente(id)
        }
        .buttonStyle(EstiloBotonConsola(tono: .principal, ancho: 180))
        let ocupado = motor.apagando(id) || motor.suspendiendo(id) || motor.continuando(id)
        Button(motor.apagando(id) ? a.t("Apagando…", "Shutting down…") : a.t("Apagar", "Shut down")) {
            motor.apagar(id)
        }
        .buttonStyle(EstiloBotonConsola(tono: .normal))
        .disabled(ocupado || motor.inicio(id) == nil)
        .help(a.t("Le pide a Windows que se apague solo, como el botón de encendido de una PC.",
                  "Asks Windows to shut itself down, like a PC's power button."))
        Button(motor.suspendiendo(id) ? a.t("Suspendiendo…", "Suspending…") : a.t("Suspender", "Suspend")) {
            motor.suspender(control)
        }
        .buttonStyle(EstiloBotonConsola(tono: .normal))
        .disabled(!control.config.puedeSuspenderWindows || ocupado || motor.inicio(id) == nil)
        .help(control.config.puedeSuspenderWindows
              ? a.t("Guarda la memoria de Windows y cierra su ventana. Al lanzarla otra vez, sigue donde estaba.",
                    "Saves Windows's memory and closes its window. Launch it again to continue where it left off.")
              : control.config.esWindowsARM
                ? a.t("Windows para ARM todavía no se puede suspender: usa disco NVMe y QEMU no puede guardar su memoria.",
                      "Windows for ARM can't be suspended yet: it uses an NVMe disk and QEMU can't save its memory.")
                : a.t("Esta cápsula se creó con disco NVMe y QEMU no puede guardar su memoria. Las cápsulas de Windows creadas desde la 1.9 (con disco SATA) sí se suspenden.",
                      "This capsule was created with an NVMe disk and QEMU can't save its memory. Windows capsules created since 1.9 (with a SATA disk) can be suspended."))
        Button(a.t("Registro", "Log")) {
            motor.mostrarRegistro(id)
        }
        .buttonStyle(EstiloBotonConsola(tono: .normal))
        Spacer(minLength: 10)
        BotonAbortar(titulo: a.t("Abortar", "Abort")) {
            motor.forzar(id)
        }
    }
}

/// Lo que ocupa el lugar de la lista de prevuelo mientras Windows corre en la ventana de QEMU.
struct TarjetaMotorQEMU: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var motor = MotorQEMU.compartido
    @ObservedObject private var carpeta = CarpetaWindows.compartida

    var body: some View {
        let a = ajustes
        let tema = a.tema
        let c = control.config
        let id = c.id
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Rotulo(texto: a.t("En órbita · QEMU", "In orbit · QEMU"))
                HStack(alignment: .center, spacing: 20) {
                    ParcheMision(nombre: c.nombre, tamano: 112)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(a.t("Windows corre en su propia ventana", "Windows is running in its own window"))
                            .font(tema.titulo(28))
                            .foregroundStyle(tema.texto)
                            .fixedSize(horizontal: false, vertical: true)
                        TiempoMision(inicio: motor.inicio(id))
                    }
                }
                Text(a.t("Haz clic en la ventana de QEMU para escribir en Windows; el puntero entra y sale solo. Para apagar, usa Inicio → Apagar en Windows o el botón Apagar de aquí. Cerrar la ventana de QEMU es como desenchufar la PC.",
                         "Click the QEMU window to type into Windows; the pointer moves in and out on its own. To shut down, use Start → Shut down in Windows or the Shut down button here. Closing the QEMU window is like unplugging the PC."))
                    .font(.system(size: 14))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                if motor.suspendiendo(id) || motor.continuando(id) {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text(motor.suspendiendo(id)
                             ? a.t("Guardando la memoria de Windows… La ventana se cierra al terminar.",
                                   "Saving Windows's memory… The window closes when it's done.")
                             : a.t("Cargando la memoria guardada: Windows sigue donde estaba en unos segundos.",
                                   "Loading the saved memory: Windows continues where it left off in a few seconds."))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(tema.texto)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .notaConsola()
                }
                if c.rutaISO != nil {
                    Text(a.t("Si la ventana dice «Press any key to boot from CD or DVD», haz clic en ella y aprieta una tecla. Cuando Windows termine de instalarse, apágalo y quita la ISO.",
                             "If the window says “Press any key to boot from CD or DVD”, click it and press a key. When Windows finishes installing, shut it down and remove the ISO."))
                        .font(.system(size: 13))
                        .foregroundStyle(tema.textoSuave)
                        .fixedSize(horizontal: false, vertical: true)
                        .notaConsola()
                }
                if c.rutaCompartida != nil {
                    SeccionPrevuelo(titulo: a.t("Esclusa de carga", "Cargo airlock"), listo: carpeta.encendido == true) {
                        ContenidoEsclusa(control: control, altoLista: 104, conTitulo: false)
                    }
                    SeccionPrevuelo(titulo: a.t("Carpeta compartida", "Shared folder"), listo: carpeta.encendido == true) {
                        CarpetaCompartidaWindows(ruta: c.rutaCompartida)
                    }
                }
                if c.portapapeles {
                    SeccionPrevuelo(titulo: a.t("Portapapeles", "Clipboard"), listo: !c.esWindowsARM) {
                        Text(c.esWindowsARM
                             ? a.t("QEMU ofrece el canal del portapapeles, pero Windows para ARM necesita un agente SPICE para ARM64, que virtio-win no trae.",
                                   "QEMU offers the clipboard channel, but Windows for ARM needs a SPICE agent for ARM64, which virtio-win doesn't include.")
                             : a.t("El texto que copies en la Mac se pega en Windows, y al revés. Si no pasa nada, instala virtio-win-guest-tools en Windows (en el disco de controladores) y reinícialo.",
                                   "Text you copy on the Mac pastes in Windows, and the other way around. If nothing happens, install virtio-win-guest-tools in Windows (on the drivers disc) and restart it."))
                            .font(.system(size: 13))
                            .foregroundStyle(tema.textoSuave)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.trailing, 12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panelConsola()
    }
}

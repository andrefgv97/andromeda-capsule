import SwiftUI
import AppKit

// MARK: - En tierra: lanzar con el motor GPU

/// En la barra de mandos de una cápsula en tierra: lanzarla con el motor GPU y los pasos para preparar Linux.
struct BotonesMotorGPU: View {
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var motor = MotorGPU.compartido

    var body: some View {
        let a = ajustes
        // Si la cápsula ya se lanza con el motor GPU, el otro botón ofrece el motor de Apple para esta vez.
        let conGPU = control.config.prefiereMotorGPU && !control.tieneEstadoGuardado
        HStack(spacing: 10) {
            VStack(alignment: .trailing, spacing: 1) {
                Rotulo(texto: a.t("Motor GPU", "GPU engine"), tamano: 10)
                Text(conGPU ? a.t("lo usa Lanzar", "Launch uses it") : a.t("experimental", "experimental"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(ajustes.tema.textoSuave)
            }
            Button(a.t("Preparar Linux", "Prepare Linux")) {
                motor.mostrarPreparacion = true
            }
            .buttonStyle(EstiloBotonConsola(tono: .normal))
            .help(a.t("Lo que hay que hacer una vez dentro de Linux antes de usar el motor GPU.",
                      "What to do once inside Linux before using the GPU engine."))
            if conGPU {
                Button(a.t("Motor normal", "Normal engine")) {
                    control.lanzar(conMotorDeApple: true)
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
                .disabled(biblioteca.trabajando != nil || control.desconectada)
                .help(a.t("Lanza esta vez con el motor de Apple, en esta ventana: con sonido y la opción de suspender.",
                          "Launches this time on Apple's engine, in this window: with sound and the option to suspend."))
            } else {
                Button(a.t("Lanzar con GPU", "Launch with GPU")) {
                    motor.lanzar(control)
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
                .disabled(!MotorGPU.disponible || biblioteca.trabajando != nil || control.desconectada || control.tieneEstadoGuardado)
                .help(control.tieneEstadoGuardado
                      ? a.t("Continúa la misión suspendida y apágala antes de usar el motor GPU.",
                            "Continue the suspended mission and shut it down before using the GPU engine.")
                      : a.t("Arranca Linux con libkrun en su propia ventana, con una tarjeta de video que usa la GPU de la Mac.",
                            "Boots Linux with libkrun in its own window, with a video card that uses the Mac's GPU."))
            }
        }
    }
}

// MARK: - En órbita con el motor GPU

/// La barra de mandos mientras la cápsula corre con el motor GPU.
struct MandosMotorGPU: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var motor = MotorGPU.compartido

    var body: some View {
        let a = ajustes
        let id = control.config.id
        Button(a.t("Ver ventana", "Show window")) {
            motor.traerAlFrente(id)
        }
        .buttonStyle(EstiloBotonConsola(tono: .principal, ancho: 180))
        Button(motor.apagando(id) ? a.t("Apagando…", "Shutting down…") : a.t("Apagar", "Shut down")) {
            motor.apagar(id)
        }
        .buttonStyle(EstiloBotonConsola(tono: .normal))
        .disabled(motor.apagando(id))
        .help(a.t("Le pide a Linux que se apague solo. Si no responde en un minuto, su ventana ofrece forzarlo.",
                  "Asks Linux to shut itself down. If it doesn't respond within a minute, its window offers to force it."))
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

/// Lo que ocupa el lugar de la lista de prevuelo mientras Linux corre en la ventana del motor GPU.
struct TarjetaMotorGPU: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var motor = MotorGPU.compartido

    var body: some View {
        let a = ajustes
        let tema = a.tema
        let c = control.config
        let id = c.id
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Rotulo(texto: a.t("En órbita · motor GPU", "In orbit · GPU engine"))
                HStack(alignment: .center, spacing: 20) {
                    ParcheMision(nombre: c.nombre, tamano: 112)
                    VStack(alignment: .leading, spacing: 10) {
                        Text(a.t("Linux corre en su propia ventana", "Linux is running in its own window"))
                            .font(tema.titulo(28))
                            .foregroundStyle(tema.texto)
                            .fixedSize(horizontal: false, vertical: true)
                        TiempoMision(inicio: motor.inicio(id))
                    }
                }
                Text(a.t("El motor GPU arranca la cápsula con libkrun y le da a Linux una tarjeta de video que puede llevar sus gráficos 3D (Vulkan) a la GPU de la Mac. Haz clic en esa ventana para escribir en Linux: el teclado y el puntero pasan directo.",
                         "The GPU engine boots the capsule with libkrun and gives Linux a video card that can send its 3D graphics (Vulkan) to the Mac's GPU. Click that window to type into Linux: the keyboard and pointer go straight through."))
                    .font(.system(size: 14))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                SeccionPrevuelo(titulo: a.t("Red", "Network"), listo: true) {
                    Text(a.t("Linux sale a internet por la red de tu Mac: recibe su dirección (192.168.127.2) solo, como con el motor normal.",
                             "Linux reaches the internet through your Mac's network: it gets its address (192.168.127.2) on its own, as with the normal engine."))
                        .font(.system(size: 13))
                        .foregroundStyle(tema.textoSuave)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SeccionPrevuelo(titulo: a.t("Portapapeles", "Clipboard"), listo: c.portapapeles) {
                    Text(c.portapapeles
                         ? a.t("El texto que copies en la Mac se pega en Linux, y al revés. Usa spice-vdagent, como con el motor normal (Ubuntu Desktop ya lo trae; en Fedora: sudo dnf install spice-vdagent).",
                               "Text you copy on the Mac pastes in Linux, and the other way around. It uses spice-vdagent, as with the normal engine (Ubuntu Desktop ships it; on Fedora: sudo dnf install spice-vdagent).")
                         : a.t("Apagado en esta cápsula. Se enciende en Integración, con la cápsula apagada.",
                               "Off for this capsule. Turn it on under Integration while the capsule is off."))
                        .font(.system(size: 13))
                        .foregroundStyle(tema.textoSuave)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SeccionPrevuelo(titulo: a.t("Carpeta compartida", "Shared folder"), listo: c.rutaCompartida != nil) {
                    if let ruta = c.rutaCompartida {
                        Text(ruta)
                            .font(.system(size: 13))
                            .foregroundStyle(tema.texto)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if c.compartidaSoloLectura {
                            Text(a.t("Solo lectura para Linux.", "Read-only for Linux."))
                                .font(.system(size: 12))
                                .foregroundStyle(tema.textoSuave)
                        }
                        ComandoMontaje(conTitulo: false)
                    } else {
                        Text(a.t("Ninguna carpeta de tu Mac está a la vista de Linux. Se elige en la lista de prevuelo, con la cápsula apagada.",
                                 "No folder from your Mac is visible to Linux. Choose one in the pre-flight checklist while the capsule is off."))
                            .font(.system(size: 13))
                            .foregroundStyle(tema.textoSuave)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                SeccionPrevuelo(titulo: a.t("Esclusa de carga", "Cargo airlock"), listo: c.usaEsclusa) {
                    if c.usaEsclusa {
                        ContenidoEsclusa(control: control, altoLista: 120, conTitulo: false)
                    } else {
                        Text(a.t("Desconectada en esta cápsula. Se conecta en Integración, con la cápsula apagada.",
                                 "Disconnected for this capsule. Connect it under Integration while the capsule is off."))
                            .font(.system(size: 13))
                            .foregroundStyle(tema.textoSuave)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text(a.t("Mientras tanto, esta cápsula no se puede lanzar con el motor normal ni cambiar de ajustes: los dos motores no pueden usar el mismo disco a la vez. El motor GPU todavía no tiene sonido.",
                         "Meanwhile this capsule can't be launched with the normal engine or have its settings changed: both engines can't use the same disk at once. The GPU engine has no sound yet."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                    .notaConsola()
            }
            .padding(.trailing, 12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panelConsola()
    }
}

// MARK: - Preparar Linux

/// Los pasos para preparar una cápsula (una sola vez) antes de lanzarla con el motor GPU.
struct HojaMotorGPU: View {
    @EnvironmentObject var ajustes: Ajustes
    @Environment(\.dismiss) private var cerrar

    /// Con el motor GPU el disco de Linux se conecta de otra forma (virtio-mmio en vez de PCI). Linux solo mete en
    /// su arranque los controladores de los discos que ve, así que hay que pedirle que meta todos. Sirve para
    /// dracut (Fedora y Ubuntu 25.10 o más nuevo) y para initramfs-tools (Debian y Ubuntu anteriores).
    /// Aceleración 3D (Vulkan con Venus) en Fedora: el Mesa con el arreglo para libkrun (las páginas de 16 KB de la
    /// Mac), del COPR que usan Podman y Lima con krunkit, fijado para que una actualización no lo reemplace.
    static let comando3D = "sudo dnf install -y dnf-plugins-core dnf-plugin-versionlock llvm18-libs mesa-vulkan-drivers vulkan-tools && sudo dnf copr enable -y slp/mesa-libkrun-vulkan && V=$(dnf repoquery -q --available --repoid=copr:copr.fedorainfracloud.org:slp:mesa-libkrun-vulkan --latest-limit=1 --qf '%{evr}' mesa-vulkan-drivers) && sudo dnf downgrade -y \"mesa-vulkan-drivers-$V\" && sudo dnf versionlock add \"mesa-vulkan-drivers-$V\""
    /// Para comprobarla: debe decir «Virtio-GPU Venus» y el nombre de la GPU de la Mac.
    static let comandoProbar3D = "vulkaninfo --summary | grep -i -A1 deviceName"

    static let comandoPreparar = "if command -v dracut > /dev/null; then echo 'hostonly=\"no\"' | sudo tee /etc/dracut.conf.d/andromeda-gpu.conf && sudo dracut --force --regenerate-all; else echo virtio_mmio | sudo tee -a /etc/initramfs-tools/modules && sudo update-initramfs -u -k all; fi"

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                ParcheMision(nombre: "GPU", tamano: 88)
                VStack(alignment: .leading, spacing: 4) {
                    Rotulo(texto: a.t("Motor GPU · experimental", "GPU engine · experimental"))
                    Text(a.t("Preparar Linux", "Prepare Linux"))
                        .font(tema.titulo(40))
                        .foregroundStyle(tema.texto)
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(a.t("El motor GPU arranca la cápsula con libkrun en vez del motor de Apple. Linux recibe una tarjeta de video que puede llevar sus gráficos 3D a la GPU de la Mac, y también red, portapapeles, la carpeta compartida y la esclusa de carga (los mismos que con el motor normal). Todavía no tiene sonido. Para la aceleración 3D, Linux necesita el Mesa de libkrun (pasos 6 y 7, en Fedora).",
                             "The GPU engine boots the capsule with libkrun instead of Apple's engine. Linux gets a video card that can send its 3D graphics to the Mac's GPU, plus network, clipboard, the shared folder and the cargo airlock (the same ones as with the normal engine). It has no sound yet. For 3D acceleration, Linux needs libkrun's Mesa (steps 6 and 7, on Fedora)."))
                        .font(.system(size: 14))
                        .foregroundStyle(tema.textoSuave)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 4)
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
        .frame(width: 700, height: 700)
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

    private var pasos: [VistaTutorial.Paso] {
        let a = ajustes
        return [
            VistaTutorial.Paso(
                titulo: a.t("Con Linux ya instalado, lánzalo con el motor normal", "With Linux installed, launch it with the normal engine"),
                texto: a.t("El motor GPU arranca desde el disco de la cápsula, así que Linux tiene que estar instalado y sin la cápsula suspendida. Pulsa Lanzar y abre la Terminal de Linux.",
                           "The GPU engine boots from the capsule's disk, so Linux must already be installed and the capsule not suspended. Press Launch and open the Linux Terminal."),
                comando: nil),
            VistaTutorial.Paso(
                titulo: a.t("Pega este comando una sola vez", "Paste this command once"),
                texto: a.t("Con el motor GPU el disco se conecta de otra forma, y Linux solo mete en su arranque los controladores de los discos que ya conoce. Este comando le pide que los meta todos. Sirve en Fedora, Ubuntu y Debian; tarda uno o dos minutos y te pide tu contraseña.",
                           "With the GPU engine the disk is connected differently, and Linux only puts the drivers for the disks it already knows into its startup. This command asks it to include them all. It works on Fedora, Ubuntu and Debian; it takes a minute or two and asks for your password."),
                comando: HojaMotorGPU.comandoPreparar),
            VistaTutorial.Paso(
                titulo: a.t("Apaga Linux", "Shut Linux down"),
                texto: a.t("Desde su menú o con Apagar. Los dos motores no pueden usar el mismo disco a la vez: mientras uno corre, el otro espera.",
                           "From its menu or with Shut down. The two engines can't use the same disk at once: while one runs, the other waits."),
                comando: nil),
            VistaTutorial.Paso(
                titulo: a.t("Pulsa Lanzar con GPU", "Press Launch with GPU"),
                texto: a.t("Linux se abre en una ventana aparte. Haz clic en ella para escribir: todo el teclado va a Linux, también ⌘. Suelta archivos sobre ella para mandarlos a la esclusa. La primera vez tarda un poco más en mostrar imagen. Si en dos minutos sigue en negro, revisa el paso 2.",
                           "Linux opens in a separate window. Click it to type: the whole keyboard goes to Linux, ⌘ included. Drop files on it to send them to the airlock. The first time it takes a little longer to show a picture. If it's still black after two minutes, check step 2."),
                comando: nil),
            VistaTutorial.Paso(
                titulo: a.t("Para apagar", "To shut down"),
                texto: a.t("Apágalo desde el menú de Linux, con Apagar en la consola o cerrando su ventana. Si Linux no responde, la ventana ofrece forzar el apagado, y en la consola está ABORTAR bajo su tapa. Lo que dice el motor queda en Registro.",
                           "Shut it down from the Linux menu, with Shut down in the console or by closing its window. If Linux doesn't respond, the window offers to force it off, and the console has ABORT under its cover. What the engine says goes to Log."),
                comando: nil),
            VistaTutorial.Paso(
                titulo: a.t("Aceleración 3D (Fedora, una sola vez)", "3D acceleration (Fedora, just once)"),
                texto: a.t("El motor ya lleva Vulkan (Venus) a la GPU de la Mac; dentro de Linux hace falta un Mesa con el arreglo para libkrun. En Fedora, con el motor GPU y la red, pega esto: instala ese Mesa (del COPR que usan Podman y Lima) y lo fija para que las actualizaciones no lo cambien. Sirve para juegos y programas con Vulkan; el escritorio sigue igual.",
                           "The engine already sends Vulkan (Venus) to the Mac's GPU; inside Linux you need a Mesa with the libkrun fix. On Fedora, with the GPU engine and its network, paste this: it installs that Mesa (from the COPR that Podman and Lima use) and pins it so updates don't replace it. It's for games and apps that use Vulkan; the desktop stays the same."),
                comando: HojaMotorGPU.comando3D),
            VistaTutorial.Paso(
                titulo: a.t("Comprueba la aceleración 3D", "Check 3D acceleration"),
                texto: a.t("Debe aparecer «Virtio-GPU Venus» con el nombre de la GPU de tu Mac (por ejemplo, Apple M1 Max). Si dice «llvmpipe», Linux sigue dibujando con el procesador: revisa el paso anterior.",
                           "It should show “Virtio-GPU Venus” with your Mac's GPU name (for example, Apple M1 Max). If it says “llvmpipe”, Linux is still drawing with the processor: check the previous step."),
                comando: HojaMotorGPU.comandoProbar3D),
        ]
    }
}

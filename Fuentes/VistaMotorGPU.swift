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
                .help(a.t("Lanza esta vez con el motor de Apple, en esta ventana: con red, sonido, carpeta compartida y esclusa.",
                          "Launches this time on Apple's engine, in this window: with network, sound, shared folder and airlock."))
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
        let id = control.config.id
        VStack(alignment: .leading, spacing: 18) {
            Rotulo(texto: a.t("En órbita · motor GPU", "In orbit · GPU engine"))
            HStack(alignment: .center, spacing: 20) {
                ParcheMision(nombre: control.config.nombre, tamano: 132)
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
            Text(a.t("Mientras tanto, esta cápsula no se puede lanzar con el motor normal ni cambiar de ajustes: los dos motores no pueden usar el mismo disco a la vez. Por ahora el motor GPU no tiene red, carpeta compartida, esclusa, sonido ni portapapeles.",
                     "Meanwhile this capsule can't be launched with the normal engine or have its settings changed: both engines can't use the same disk at once. For now the GPU engine has no network, shared folder, airlock, sound or clipboard."))
                .font(.system(size: 13))
                .foregroundStyle(tema.textoSuave)
                .fixedSize(horizontal: false, vertical: true)
                .notaConsola()
            Spacer(minLength: 0)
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
                    Text(a.t("El motor GPU arranca la cápsula con libkrun en vez del motor de Apple. Linux recibe una tarjeta de video que puede llevar sus gráficos 3D a la GPU de la Mac. Esta primera versión prueba lo básico: que Linux arranque, se vea y responda al teclado y al puntero. La aceleración 3D dentro de Linux llega en la siguiente.",
                             "The GPU engine boots the capsule with libkrun instead of Apple's engine. Linux gets a video card that can send its 3D graphics to the Mac's GPU. This first version tests the basics: that Linux boots, shows up and responds to the keyboard and pointer. 3D acceleration inside Linux comes in the next one."))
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
                texto: a.t("Linux se abre en una ventana aparte. Haz clic en ella para escribir: todo el teclado va a Linux, también ⌘. La primera vez tarda un poco más en mostrar imagen. Si en dos minutos sigue en negro, revisa el paso 2.",
                           "Linux opens in a separate window. Click it to type: the whole keyboard goes to Linux, ⌘ included. The first time it takes a little longer to show a picture. If it's still black after two minutes, check step 2."),
                comando: nil),
            VistaTutorial.Paso(
                titulo: a.t("Para apagar", "To shut down"),
                texto: a.t("Apágalo desde el menú de Linux, con Apagar en la consola o cerrando su ventana. Si Linux no responde, la ventana ofrece forzar el apagado, y en la consola está ABORTAR bajo su tapa. Lo que dice el motor queda en Registro.",
                           "Shut it down from the Linux menu, with Shut down in the console or by closing its window. If Linux doesn't respond, the window offers to force it off, and the console has ABORT under its cover. What the engine says goes to Log."),
                comando: nil),
        ]
    }
}

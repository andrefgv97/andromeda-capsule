import SwiftUI
import AppKit
import Virtualization

/// La consola de una cápsula: en tierra muestra la lista de prevuelo; en órbita, su pantalla y el medidor de oxígeno.
struct VistaCapsula: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var modo = ModoPantallaCompleta.compartido
    @ObservedObject private var motor = MotorGPU.compartido
    @ObservedObject private var qemu = MotorQEMU.compartido

    var body: some View {
        // A pantalla completa solo queda la pantalla de Linux. La cabecera, los instrumentos y los mandos se
        // quitan alrededor de ella, sin moverla de su lugar en la vista, para que la pantalla no se vuelva a crear.
        let completa = modo.soloPantalla && control.estaActiva
        VStack(spacing: completa ? 0 : 14) {
            if !completa {
                Cabecera(control: control)
            }
            if control.estaActiva, let maquina = control.maquina {
                HStack(alignment: .top, spacing: completa ? 0 : 14) {
                    ZStack {
                        MarcoMonitor(sinMarco: completa) {
                            PantallaVM(maquina: maquina,
                                       capturarAtajos: control.config.atajosDelSistema,
                                       adaptarPantalla: control.config.adaptaPantalla,
                                       aceptaArchivos: control.esclusaConectada,
                                       alSoltar: { urls in control.esclusa.enviar(urls) })
                        }
                        if let momento = control.momentoLanzamiento, Date().timeIntervalSince(momento) < 4 {
                            CuentaRegresiva(inicio: momento)
                                .id(momento)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if !completa {
                        VStack(spacing: 14) {
                            ColumnaOxigeno(control: control)
                            if control.esclusaConectada || control.config.usaEsclusa {
                                PanelEsclusa(control: control)
                            }
                        }
                        .frame(width: 290)
                    }
                }
            } else if control.desconectada {
                TarjetaDesconectada(control: control)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if qemu.activa(control.config.id) {
                HStack(alignment: .top, spacing: 14) {
                    TarjetaMotorQEMU(control: control)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ColumnaTierra(control: control)
                        .frame(width: 310)
                }
            } else if motor.activa(control.config.id) {
                HStack(alignment: .top, spacing: 14) {
                    TarjetaMotorGPU(control: control)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ColumnaTierra(control: control)
                        .frame(width: 310)
                }
            } else {
                HStack(alignment: .top, spacing: 14) {
                    ListaPrevuelo(control: control)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ColumnaTierra(control: control)
                        .frame(width: 310)
                }
            }
            if !completa {
                BarraMandos(control: control)
            }
        }
        .sheet(isPresented: $motor.mostrarPreparacion) {
            HojaMotorGPU()
                .environmentObject(ajustes)
        }
    }
}

// MARK: - Cabecera

struct Cabecera: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var motor = MotorGPU.compartido
    @ObservedObject private var qemu = MotorQEMU.compartido

    var body: some View {
        let a = ajustes
        let tema = a.tema
        HStack(alignment: .center, spacing: 16) {
            ParcheMision(nombre: control.config.nombre, tamano: 74)
            VStack(alignment: .leading, spacing: 4) {
                Text(control.config.nombre)
                    .font(tema.titulo(30))
                    .foregroundStyle(tema.texto)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(control.config.resumen)
                    .font(.system(size: 14))
                    .foregroundStyle(tema.textoSuave)
                if let aviso = control.aviso {
                    Text(aviso)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(tema.peligro)
                        .lineLimit(2)
                        .onTapGesture { control.aviso = nil }
                        .help(a.t("Clic para ocultar", "Click to dismiss"))
                }
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 8) {
                if control.estaActiva {
                    TiempoMision(inicio: control.inicioMision)
                } else {
                    Text(control.textoEstado(a))
                        .textCase(.uppercase)
                        .font(tema.rotulo(14))
                        .tracking(2)
                        .foregroundStyle(tema.textoSuave)
                }
                PanelAnunciadores(control: control)
            }
        }
        .panelConsola()
    }
}

struct PanelAnunciadores: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var gpu = MotorGPU.compartido
    @ObservedObject private var qemu = MotorQEMU.compartido

    var body: some View {
        let a = ajustes
        let tema = a.tema
        let id = control.config.id
        let transiciones: [VZVirtualMachine.State] = [.starting, .pausing, .resuming, .stopping, .saving, .restoring]
        // En la ventana de otro motor: con energía desde que arranca; en órbita cuando ya corre.
        let enOtraVentana = gpu.activa(id) || qemu.activa(id)
        let corriendoFuera = gpu.inicio(id) != nil || qemu.inicio(id) != nil
        let cambiandoFuera = (enOtraVentana && !corriendoFuera) || gpu.apagando(id) || qemu.apagando(id)
        let enTransicion = transiciones.contains(control.estado) || cambiandoFuera
        let globoInflado = control.estaActiva && control.objetivoMB < control.config.memoriaMB
        let alerta = control.aviso != nil || control.estado == .error || control.presion == .critica
        HStack(spacing: 6) {
            Anunciador(texto: a.t("Energía", "Power"), activo: control.estaActiva || enOtraVentana, color: tema.exito)
            Anunciador(texto: a.t("Órbita", "Orbit"), activo: control.estado == .running || corriendoFuera, color: tema.exito)
            Anunciador(texto: a.t("Pausa", "Hold"), activo: control.estado == .paused || enTransicion,
                       color: tema.acento, parpadea: enTransicion)
            Anunciador(texto: a.t("Globo", "Balloon"), activo: globoInflado, color: tema.lectura)
            Anunciador(texto: a.t("Alerta", "Caution"), activo: alerta, color: tema.peligro, parpadea: true)
        }
    }
}

// MARK: - Barra de mandos

struct BarraMandos: View {
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var motor = MotorGPU.compartido
    @ObservedObject private var qemu = MotorQEMU.compartido

    var body: some View {
        let a = ajustes
        let windows = control.config.esWindows
        let conBotonesGPU = motor.visible && !windows
        HStack(spacing: 10) {
            if control.estaActiva {
                if control.estado == .paused {
                    Button(a.t("Reanudar", "Resume")) { control.reanudar() }
                        .buttonStyle(EstiloBotonConsola(tono: .principal))
                } else {
                    Button(a.t("Pausa", "Hold")) { control.pausar() }
                        .buttonStyle(EstiloBotonConsola(tono: .normal))
                        .disabled(control.estado != .running)
                }
                Button(a.t("Apagar", "Shut down")) { control.pedirApagado() }
                    .buttonStyle(EstiloBotonConsola(tono: .normal))
                    .disabled(control.estado != .running)
                    .help(a.t("Le pide a Linux que se apague solo, como el botón de encendido de una PC.",
                              "Asks Linux to shut itself down, like a PC's power button."))
                // macOS solo permite guardar el estado de una máquina virtual en Mac con Apple Silicon.
                if ControladorCapsula.suspenderDisponible {
                    Button(a.t("Suspender", "Suspend")) { control.suspender() }
                        .buttonStyle(EstiloBotonConsola(tono: .normal))
                        .disabled(!control.admiteSuspender || !(control.estado == .running || control.estado == .paused))
                        .help(control.admiteSuspender
                              ? a.t("Guarda la memoria de la cápsula y la apaga. Al lanzarla, continúa donde estaba.",
                                    "Saves the capsule's memory and powers it off. Launch it again to continue where it was.")
                              : a.t("Con la ISO conectada o con esta configuración, macOS no permite guardar el estado.",
                                    "With the ISO attached or with this configuration, macOS can't save the state."))
                }
                Button(a.t("Pantalla completa", "Full screen")) {
                    ModoPantallaCompleta.compartido.entrar()
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
                .help(a.t("Linux ocupa toda la pantalla. Para salir, lleva el cursor al borde de arriba.",
                          "Linux fills the whole screen. To exit, move the pointer to the top edge."))
                Spacer(minLength: 10)
                BotonAbortar(titulo: a.t("Abortar", "Abort")) {
                    control.abortar()
                }
            } else if qemu.activa(control.config.id) {
                MandosMotorQEMU(control: control)
            } else if motor.activa(control.config.id) {
                MandosMotorGPU(control: control)
            } else {
                Button(control.tieneEstadoGuardado ? a.t("Continuar misión", "Continue mission") : a.t("Lanzar", "Launch")) {
                    control.lanzar()
                }
                .buttonStyle(EstiloBotonConsola(tono: .principal, ancho: 180))
                .disabled(biblioteca.trabajando != nil || control.desconectada || (windows && !qemu.listo))
                .keyboardShortcut(.return, modifiers: .command)
                .help(ayudaLanzar)
                // Con los mandos del motor GPU no cabe la pista del atajo; el atajo sigue funcionando.
                if !conBotonesGPU {
                    Text(a.t("⌘↩ también lanza", "⌘↩ also launches"))
                        .font(.system(size: 12))
                        .foregroundStyle(ajustes.tema.textoSuave)
                }
                Spacer(minLength: 10)
                if conBotonesGPU {
                    BotonesMotorGPU(control: control)
                }
            }
        }
        .panelConsola(relleno: 12)
    }

    /// Con qué arranca «Lanzar» esta cápsula.
    private var ayudaLanzar: String {
        let a = ajustes
        if control.config.esWindows {
            return qemu.listo
                ? a.t("Abre Windows con QEMU, en su propia ventana.", "Opens Windows with QEMU, in its own window.")
                : a.t("Primero descarga QEMU en la lista de prevuelo.", "Download QEMU in the pre-flight checklist first.")
        }
        if control.config.prefiereMotorGPU && MotorGPU.disponible && !control.tieneEstadoGuardado {
            return a.t("Arranca con el motor GPU, en su propia ventana (lo elegiste en Editar ajustes).",
                       "Starts on the GPU engine, in its own window (chosen in Edit settings).")
        }
        return a.t("Arranca con el motor de Apple, en esta ventana.", "Starts on Apple's engine, in this window.")
    }
}

// MARK: - En órbita: oxígeno (RAM)

struct ColumnaOxigeno: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula

    var body: some View {
        let a = ajustes
        let tema = a.tema
        let asignada = control.config.memoriaMB
        let minimo = Double(min(control.minimoMB, asignada - 256))
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Rotulo(texto: a.t("Oxígeno · RAM", "Oxygen · RAM"))
                MedidorOxigeno(
                    fraccion: Double(control.objetivoMB) / Double(max(asignada, 1)),
                    valor: Formato.memoria(control.objetivoMB),
                    detalle: a.t("de \(Formato.memoria(asignada))", "of \(Formato.memoria(asignada))"))
                    .frame(maxWidth: .infinity)
                Text(a.t("La aguja marca cuánta RAM le prestas a la cápsula. Lo que baje, regresa a tu Mac.",
                         "The needle shows how much RAM you lend the capsule. Whatever it drops goes back to your Mac."))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(a.t("Válvula automática", "Automatic valve"), isOn: $control.modoAutomatico)
                    .toggleStyle(EstiloPalanca())
                Text(textoPresion)
                    .font(.system(size: 12))
                    .foregroundStyle(control.presion == .normal ? tema.textoSuave : tema.peligro)
                    .fixedSize(horizontal: false, vertical: true)
                Slider(value: objetivo, in: minimo...Double(asignada), step: 256)
                    .disabled(control.modoAutomatico || control.estado != .running)
                HStack {
                    Text(Formato.memoria(Int(minimo)))
                    Spacer()
                    Text(Formato.memoria(asignada))
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(tema.textoSuave)
                if let paquete = Rutas.externo(control.config.id) {
                    Text(a.t("Corre desde «\(Discos.nombre(de: paquete))»: no lo desconectes mientras la cápsula esté en órbita.",
                             "Running from “\(Discos.nombre(de: paquete))”: don't disconnect it while the capsule is in orbit."))
                        .font(.system(size: 12))
                        .foregroundStyle(tema.textoSuave)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let ruta = control.config.rutaCompartida, !ruta.isEmpty {
                    ComandoMontaje()
                        .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .panelConsola()
    }

    private var objetivo: Binding<Double> {
        Binding(
            get: { Double(control.objetivoMB) },
            set: { valor in control.fijarObjetivo(Int(valor)) })
    }

    private var textoPresion: String {
        let a = ajustes
        switch control.presion {
        case .normal:
            return a.t("Memoria del Mac: tranquila.", "Mac memory: calm.")
        case .aviso:
            return control.modoAutomatico
                ? a.t("Memoria del Mac: presión alta. La válvula devuelve una cuarta parte.", "Mac memory: high pressure. The valve returns a quarter.")
                : a.t("Memoria del Mac: presión alta.", "Mac memory: high pressure.")
        case .critica:
            return control.modoAutomatico
                ? a.t("Memoria del Mac: presión crítica. La válvula devuelve la mitad.", "Mac memory: critical pressure. The valve returns half.")
                : a.t("Memoria del Mac: presión crítica.", "Mac memory: critical pressure.")
        }
    }
}

struct ComandoMontaje: View {
    @EnvironmentObject var ajustes: Ajustes
    /// Dentro de una sección de la lista el título ya lo pone la sección.
    var conTitulo = true
    @State private var copiado = false

    static let comando = "sudo mkdir -p /mnt/compartida && sudo mount -t virtiofs \(ControladorCapsula.etiquetaCompartida) /mnt/compartida"

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 6) {
            if conTitulo {
                Rotulo(texto: a.t("Carpeta compartida", "Shared folder"))
            }
            Text(a.t("Dentro de Linux, en la Terminal:", "Inside Linux, in the Terminal:"))
                .font(.system(size: 12))
                .foregroundStyle(tema.textoSuave)
            Text(ComandoMontaje.comando)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(tema.lectura)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.45)))
            Button(copiado ? a.t("Copiado", "Copied") : a.t("Copiar comando", "Copy command")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(ComandoMontaje.comando, forType: .string)
                copiado = true
            }
            .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
        }
    }
}

// MARK: - En tierra: lista de prevuelo

struct ListaPrevuelo: View {
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var qemu = MotorQEMU.compartido
    @ObservedObject private var controladores = ControladoresWindows.compartido
    @ObservedObject private var carpetaWindows = CarpetaWindows.compartida

    /// Donde Microsoft publica la ISO de Windows 11 para PC con Intel o AMD (x64).
    static let descargaWindows = URL(string: "https://www.microsoft.com/software-download/windows11")!
    /// Y la de Windows 11 para ARM (la de las cápsulas de Windows en Apple Silicon).
    static let descargaWindowsARM = URL(string: "https://www.microsoft.com/software-download/windows11arm64")!

    static func descarga(_ config: ConfigCapsula) -> URL {
        config.esWindowsARM ? descargaWindowsARM : descargaWindows
    }

    var body: some View {
        let a = ajustes
        let tema = a.tema
        let c = control.config
        let windows = c.esWindows
        let sistema = c.sistemaReal.nombre
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Rotulo(texto: a.t("Lista de prevuelo", "Pre-flight checklist"))
                if control.tieneEstadoGuardado {
                    TarjetaSuspendida(control: control)
                }
                if windows {
                    SeccionPrevuelo(titulo: a.t("Motor QEMU", "QEMU engine"), listo: qemu.listo) {
                        EstadoPaqueteQEMU()
                    }
                }
                SeccionPrevuelo(titulo: a.t("Medio de instalación", "Installation media"), listo: c.rutaISO != nil) {
                    if let iso = c.rutaISO {
                        Text(URL(fileURLWithPath: iso).lastPathComponent)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(tema.texto)
                        Text(iso)
                            .font(.system(size: 11))
                            .foregroundStyle(tema.textoSuave)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(a.t("Cuando termines de instalar \(sistema), quita la ISO para que la cápsula arranque desde su disco.",
                                 "Once \(sistema) is installed, remove the ISO so the capsule boots from its own disk."))
                            .font(.system(size: 12))
                            .foregroundStyle(tema.textoSuave)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            Button(a.t("Cambiar ISO…", "Change ISO…")) {
                                if let ruta = Elegir.iso(a) { cambiar { $0.rutaISO = ruta } }
                            }
                            .buttonStyle(EstiloBotonConsola(tono: .normal))
                            Button(a.t("Quitar ISO", "Remove ISO")) {
                                cambiar { $0.rutaISO = nil }
                            }
                            .buttonStyle(EstiloBotonConsola(tono: .normal))
                        }
                    } else {
                        Text(a.t("Sin ISO: la cápsula arranca desde su propio disco.", "No ISO: the capsule boots from its own disk."))
                            .font(.system(size: 13))
                            .foregroundStyle(tema.textoSuave)
                        if windows {
                            Text(c.esWindowsARM
                                 ? a.t("Para instalar Windows 11, descarga de Microsoft la imagen de disco (ISO) para dispositivos Arm64 y conéctala aquí.",
                                       "To install Windows 11, download the disk image (ISO) for Arm64 devices from Microsoft and attach it here.")
                                 : a.t("Para instalar Windows 11, descarga de Microsoft la imagen de disco (ISO) para dispositivos x64 y conéctala aquí.",
                                       "To install Windows 11, download the disk image (ISO) for x64 devices from Microsoft and attach it here."))
                                .font(.system(size: 12))
                                .foregroundStyle(tema.textoSuave)
                                .fixedSize(horizontal: false, vertical: true)
                            Link(a.t("Abrir la página de descarga de Microsoft", "Open Microsoft's download page"),
                                 destination: ListaPrevuelo.descarga(c))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(tema.acento)
                                .help(a.t("Se abre en tu navegador.", "Opens in your browser."))
                        }
                        if !windows {
                            DescargaAndromedaLinux(capsula: c.id) { iso in
                                cambiar { $0.rutaISO = iso.path }
                            }
                            .padding(.vertical, 4)
                        }
                        Button(windows ? a.t("Conectar ISO…", "Attach ISO…") : a.t("Conectar otra ISO…", "Attach another ISO…")) {
                            if let ruta = Elegir.iso(a) { cambiar { $0.rutaISO = ruta } }
                        }
                        .buttonStyle(EstiloBotonConsola(tono: .normal))
                    }
                }
                if windows {
                    SeccionPrevuelo(titulo: a.t("Controladores (virtio-win)", "Drivers (virtio-win)"),
                                    listo: controladores.estado == .listo && c.usaDiscoControladores) {
                        EstadoControladoresWindows(conectado: enlaceControladores, arm: c.esWindowsARM)
                    }
                    SeccionPrevuelo(titulo: a.t("Carpeta compartida", "Shared folder"),
                                    listo: c.rutaCompartida != nil && carpetaWindows.encendido == true) {
                        CarpetaCompartidaWindows(ruta: c.rutaCompartida) { nueva in
                            cambiar { $0.rutaCompartida = nueva }
                        }
                    }
                    // Windows solo ve la Mac por la red: la esclusa es la carpeta Esclusa de la carpeta compartida.
                    SeccionPrevuelo(titulo: a.t("Esclusa de carga", "Cargo airlock"),
                                    listo: c.rutaCompartida != nil && carpetaWindows.encendido == true) {
                        if c.rutaCompartida != nil {
                            ContenidoEsclusa(control: control, conTitulo: false)
                        } else {
                            Text(a.t("La esclusa de Windows es la carpeta Esclusa dentro de la carpeta compartida (en Windows, \(CarpetaWindows.unidad)\\Esclusa): primero comparte una carpeta.",
                                     "Windows's airlock is the Esclusa folder inside the shared folder (\(CarpetaWindows.unidad)\\Esclusa in Windows): share a folder first."))
                                .font(.system(size: 13))
                                .foregroundStyle(tema.textoSuave)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    SeccionPrevuelo(titulo: a.t("Integración", "Integration"), listo: true) {
                        Toggle(a.t("Sonido de Windows en las bocinas del Mac", "Windows sound on the Mac's speakers"), isOn: enlace(\.audio))
                            .toggleStyle(EstiloPalanca())
                        Toggle(a.t("Copiar y pegar texto entre Mac y Windows", "Copy and paste text between Mac and Windows"),
                               isOn: enlace(\.portapapeles))
                            .toggleStyle(EstiloPalanca())
                            .help(a.t("Usa el agente SPICE dentro de Windows, que viene en virtio-win-guest-tools (en el disco de controladores).",
                                      "Uses the SPICE agent inside Windows, which comes with virtio-win-guest-tools (on the drivers disc)."))
                        if BarraTactil.existe || qemu.muestra {
                            InterruptorTouchBarWindows()
                        }
                        NotaWindows(arm: c.esWindowsARM)
                    }
                } else {
                    seccionesLinux(c)
                }
                HStack(spacing: 10) {
                    Lectura(etiqueta: a.t("Procesadores", "Processors"), valor: "\(c.cpus)")
                    Lectura(etiqueta: "RAM", valor: Formato.memoria(c.memoriaMB))
                    Lectura(etiqueta: a.t("Disco usado", "Disk used"), valor: usoDisco)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .panelConsola()
    }

    /// Lo que solo tienen las cápsulas de Linux: carpeta compartida, esclusa y el resto de la integración.
    @ViewBuilder
    private func seccionesLinux(_ c: ConfigCapsula) -> some View {
        let a = ajustes
        let tema = a.tema
        SeccionPrevuelo(titulo: a.t("Carpeta compartida", "Shared folder"), listo: c.rutaCompartida != nil) {
            if let ruta = c.rutaCompartida {
                Text(ruta)
                    .font(.system(size: 13))
                    .foregroundStyle(tema.texto)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Toggle(a.t("Solo lectura para Linux", "Read-only for Linux"), isOn: enlace(\.compartidaSoloLectura))
                    .toggleStyle(EstiloPalanca())
                AvisoCarpetaAmplia(ruta: ruta, soloLectura: c.compartidaSoloLectura)
                HStack(spacing: 8) {
                    Button(a.t("Cambiar carpeta…", "Change folder…")) {
                        if let nueva = Elegir.carpeta(a) { cambiar { $0.rutaCompartida = nueva } }
                    }
                    .buttonStyle(EstiloBotonConsola(tono: .normal))
                    Button(a.t("Dejar de compartir", "Stop sharing")) {
                        cambiar { $0.rutaCompartida = nil }
                    }
                    .buttonStyle(EstiloBotonConsola(tono: .normal))
                }
            } else {
                Text(a.t("Ninguna carpeta de tu Mac está a la vista de Linux.", "No folder from your Mac is visible to Linux."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                Button(a.t("Compartir una carpeta…", "Share a folder…")) {
                    if let nueva = Elegir.carpeta(a) { cambiar { $0.rutaCompartida = nueva } }
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
            }
        }
        SeccionPrevuelo(titulo: a.t("Esclusa de carga", "Cargo airlock"), listo: c.usaEsclusa) {
            if c.usaEsclusa {
                ContenidoEsclusa(control: control, conTitulo: false)
            } else {
                Text(a.t("Desconectada: no se pueden arrastrar archivos entre la Mac y Linux. Conéctala abajo, en Integración.",
                         "Disconnected: files can't be dragged between the Mac and Linux. Connect it below, under Integration."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        SeccionPrevuelo(titulo: a.t("Integración", "Integration"), listo: true) {
            Toggle(a.t("Sonido de Linux en las bocinas del Mac", "Linux sound on the Mac's speakers"), isOn: enlace(\.audio))
                .toggleStyle(EstiloPalanca())
            Toggle(a.t("Copiar y pegar entre Mac y Linux", "Copy and paste between Mac and Linux"), isOn: enlace(\.portapapeles))
                .toggleStyle(EstiloPalanca())
            Toggle(a.t("Esclusa de carga: arrastrar archivos entre Mac y Linux", "Cargo airlock: drag files between Mac and Linux"),
                   isOn: enlaceEsclusa)
                .toggleStyle(EstiloPalanca())
            Toggle(a.t("Mandar a Linux los atajos del sistema (⌘Tab y similares)", "Send system shortcuts to Linux (⌘Tab and similar)"),
                   isOn: enlace(\.atajosDelSistema))
                .toggleStyle(EstiloPalanca())
        }
    }

    private func cambiar(_ cambio: (inout ConfigCapsula) -> Void) {
        var nueva = control.config
        cambio(&nueva)
        biblioteca.actualizar(nueva)
    }

    private func enlace(_ ruta: WritableKeyPath<ConfigCapsula, Bool>) -> Binding<Bool> {
        Binding(
            get: { control.config[keyPath: ruta] },
            set: { valor in
                var nueva = control.config
                nueva[keyPath: ruta] = valor
                biblioteca.actualizar(nueva)
            })
    }

    private var enlaceControladores: Binding<Bool> {
        Binding(
            get: { control.config.usaDiscoControladores },
            set: { valor in
                var nueva = control.config
                nueva.discoControladores = valor
                biblioteca.actualizar(nueva)
            })
    }

    private var enlaceEsclusa: Binding<Bool> {
        Binding(
            get: { control.config.usaEsclusa },
            set: { valor in
                var nueva = control.config
                nueva.esclusa = valor
                biblioteca.actualizar(nueva)
            })
    }

    private var usoDisco: String {
        let valores = try? Rutas.disco(control.config.id).resourceValues(forKeys: [.totalFileAllocatedSizeKey])
        let bytes = valores?.totalFileAllocatedSize ?? 0
        return String(format: "%.1f / %d GB", Double(bytes) / 1_073_741_824, control.config.discoGB)
    }
}

/// Un punto de la lista de prevuelo con su luz de listo.
struct SeccionPrevuelo<Contenido: View>: View {
    @EnvironmentObject var ajustes: Ajustes
    let titulo: String
    let listo: Bool
    let contenido: Contenido

    init(titulo: String, listo: Bool, @ViewBuilder contenido: () -> Contenido) {
        self.titulo = titulo
        self.listo = listo
        self.contenido = contenido()
    }

    var body: some View {
        let tema = ajustes.tema
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(listo ? tema.exito : Color(hex: 0x3A4245))
                .frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.5), lineWidth: 1))
                .shadow(color: listo ? tema.exito.opacity(0.8) : Color.clear, radius: 4)
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: 8) {
                Text(titulo)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tema.texto)
                contenido
            }
        }
    }
}

struct TarjetaSuspendida: View {
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula

    var body: some View {
        let a = ajustes
        let tema = a.tema
        HStack(alignment: .top, spacing: 12) {
            Anunciador(texto: a.t("Suspendida", "Suspended"), activo: true, color: tema.lectura)
            VStack(alignment: .leading, spacing: 8) {
                Text(control.config.esWindows
                     ? a.t("Windows guardó su memoria al suspenderse. Al lanzar la cápsula, QEMU la carga y Windows sigue donde se quedó. Si cambias su hardware (CPU, RAM, ISO, controladores, pantalla, sonido o portapapeles), ese estado se descarta.",
                           "Windows saved its memory when suspended. Launch the capsule and QEMU loads it, so Windows continues where it left off. Changing its hardware (CPU, RAM, ISO, drivers, display, sound or clipboard) discards that state.")
                     : a.t("La cápsula guardó su memoria al suspenderse. Al lanzarla, continúa donde se quedó. Si cambias su hardware (CPU, RAM, ISO, carpeta, sonido, portapapeles o esclusa), ese estado se descarta.",
                           "The capsule saved its memory when suspended. Launch it to continue where it left off. Changing its hardware (CPU, RAM, ISO, folder, sound, clipboard or airlock) discards that state."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.texto)
                    .fixedSize(horizontal: false, vertical: true)
                Button(a.t("Descartar estado guardado", "Discard saved state")) {
                    biblioteca.descartarEstado(control.config.id)
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.25)))
    }
}

// MARK: - Sin disco: pérdida de señal

/// La cápsula vive en un disco que no está conectado.
struct TarjetaDesconectada: View {
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @State private var confirmarQuitar = false

    var body: some View {
        let a = ajustes
        let tema = a.tema
        let id = control.config.id
        let paquete = Rutas.paquete(id)
        let disco = Discos.nombre(de: paquete)
        HStack(alignment: .center, spacing: 32) {
            // El parche de la cápsula, apagado: sin disco no hay señal.
            ParcheMision(nombre: control.config.nombre, tamano: 170)
                .saturation(0.2)
                .opacity(0.75)
            VStack(alignment: .leading, spacing: 12) {
                Anunciador(texto: a.t("Sin señal", "No signal"), activo: true, color: tema.peligro, parpadea: true)
                Text(a.t("Pérdida de señal", "Loss of signal"))
                    .font(tema.titulo(40))
                    .foregroundStyle(tema.texto)
                Text(a.t("Esta cápsula vive en el disco «\(disco)», que no está conectado. Conéctalo y aparecerá sola.",
                         "This capsule lives on the “\(disco)” disk, which isn't connected. Plug it in and it will show up on its own."))
                    .font(.system(size: 14))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                Text(paquete.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(tema.textoSuave)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .truncationMode(.middle)
                Text(a.t("Si la moviste a otra carpeta, búscala con Importar cápsula… Si el disco sí está conectado, revisa que Andromeda Capsule tenga permiso en Ajustes del Sistema → Privacidad y seguridad → Archivos y carpetas.",
                         "If you moved it to another folder, find it with Import capsule… If the disk is connected, check that Andromeda Capsule has access in System Settings → Privacy & Security → Files and Folders."))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button(a.t("Buscar de nuevo", "Look again")) {
                        biblioteca.cargar()
                    }
                    .buttonStyle(EstiloBotonConsola(tono: .normal))
                    Button(a.t("Quitar de la lista", "Remove from list")) {
                        confirmarQuitar = true
                    }
                    .buttonStyle(EstiloBotonConsola(tono: .peligro))
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: 520, alignment: .leading)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panelConsola()
        .confirmationDialog(a.t("¿Quitar «\(control.config.nombre)» de la lista?", "Remove “\(control.config.nombre)” from the list?"),
                            isPresented: $confirmarQuitar) {
            Button(a.t("Quitar de la lista", "Remove from list"), role: .destructive) {
                biblioteca.eliminar(id)
            }
            Button(a.t("Cancelar", "Cancel"), role: .cancel) { }
        } message: {
            Text(a.t("La cápsula se queda en su disco. Para volver a usarla, conecta el disco y búscala con Importar cápsula…",
                     "The capsule stays on its disk. To use it again, connect the disk and find it with Import capsule…"))
        }
    }
}

// MARK: - En tierra: instantáneas y hangar

struct ColumnaTierra: View {
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @State private var porRestaurar: Instantanea?
    @State private var porBorrar: Instantanea?
    @State private var confirmarEliminar = false

    var body: some View {
        let a = ajustes
        let tema = a.tema
        let id = control.config.id
        let lista = biblioteca.instantaneas[id] ?? []
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Rotulo(texto: a.t("Instantáneas", "Snapshots"))
                if lista.isEmpty {
                    Text(a.t("Toma una antes de experimentar: si algo se rompe, vuelves a ella en segundos.",
                             "Take one before experimenting: if something breaks, you can go back to it in seconds."))
                        .font(.system(size: 12))
                        .foregroundStyle(tema.textoSuave)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(lista) { instantanea in
                                FilaInstantanea(instantanea: instantanea,
                                                alRestaurar: { porRestaurar = instantanea },
                                                alBorrar: { porBorrar = instantanea })
                            }
                        }
                    }
                    .frame(maxHeight: 230)
                }
                Button(a.t("Tomar instantánea", "Take snapshot")) {
                    biblioteca.tomarInstantanea(id, nombre: nombreNuevo())
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
                .disabled(biblioteca.trabajando != nil || control.tieneEstadoGuardado)
                .help(control.tieneEstadoGuardado
                      ? a.t("Descarta o continúa la misión suspendida antes de tomar una instantánea.",
                            "Discard or continue the suspended mission before taking a snapshot.")
                      : a.t("Guarda el disco tal como está ahora.", "Saves the disk as it is right now."))
                .confirmationDialog(a.t("¿Borrar esta instantánea?", "Delete this snapshot?"),
                                    isPresented: hayPorBorrar, presenting: porBorrar) { instantanea in
                    Button(a.t("Borrar «\(instantanea.nombre)»", "Delete “\(instantanea.nombre)”"), role: .destructive) {
                        biblioteca.borrarInstantanea(id, instantanea)
                    }
                    Button(a.t("Cancelar", "Cancel"), role: .cancel) { }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .panelConsola()
            .confirmationDialog(a.t("¿Volver a esta instantánea?", "Restore this snapshot?"),
                                isPresented: hayPorRestaurar, presenting: porRestaurar) { instantanea in
                Button(a.t("Volver a «\(instantanea.nombre)»", "Restore “\(instantanea.nombre)”"), role: .destructive) {
                    biblioteca.restaurarInstantanea(id, instantanea)
                }
                Button(a.t("Cancelar", "Cancel"), role: .cancel) { }
            } message: { _ in
                Text(a.t("El disco de la cápsula regresa a como estaba en ese momento. Lo que hiciste después se pierde.",
                         "The capsule's disk goes back to how it was at that moment. Anything you did afterwards is lost."))
            }

            VStack(alignment: .leading, spacing: 8) {
                Rotulo(texto: a.t("Hangar", "Hangar"))
                Text(biblioteca.descripcionLugar(id, a))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                    .lineLimit(1)
                    .help(Rutas.paquete(id).path)
                Button(a.t("Editar ajustes", "Edit settings")) {
                    biblioteca.capsulaEnEdicion = control.config
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
                Button(a.t("Duplicar", "Duplicate")) {
                    biblioteca.duplicar(id)
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
                .disabled(biblioteca.trabajando != nil || control.tieneEstadoGuardado || control.ocupada)
                .help(control.tieneEstadoGuardado
                      ? a.t("Continúa la misión suspendida y apágala, o descarta su estado, antes de duplicarla.",
                            "Continue the suspended mission and shut it down, or discard its state, before duplicating it.")
                      : a.t("Hace otra cápsula igual, con su disco tal como está ahora, junto a la original. En APFS es al instante y no ocupa espacio extra hasta que algo cambia.",
                            "Makes another identical capsule, with its disk as it is now, next to the original. On APFS it's instant and takes no extra space until something changes."))
                Button(a.t("Exportar copia…", "Export a copy…")) {
                    biblioteca.exportar(id)
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
                .disabled(biblioteca.trabajando != nil)
                Button(a.t("Mostrar en Finder", "Show in Finder")) {
                    biblioteca.mostrarEnFinder(id)
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
                Button(a.t("Mandar a la Papelera", "Move to Trash")) {
                    confirmarEliminar = true
                }
                .buttonStyle(EstiloBotonConsola(tono: .peligro, expandir: true))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .panelConsola()
            .confirmationDialog(a.t("¿Mandar «\(control.config.nombre)» a la Papelera?", "Move “\(control.config.nombre)” to the Trash?"),
                                isPresented: $confirmarEliminar) {
                Button(a.t("Mandar a la Papelera", "Move to Trash"), role: .destructive) {
                    biblioteca.eliminar(id)
                }
                Button(a.t("Cancelar", "Cancel"), role: .cancel) { }
            } message: {
                if let paquete = Rutas.externo(id) {
                    Text(a.t("Se va con su disco virtual y sus instantáneas a la Papelera de «\(Discos.nombre(de: paquete))». Mientras no la vacíes, la puedes recuperar.",
                             "It goes with its virtual disk and snapshots to the Trash on “\(Discos.nombre(de: paquete))”. Until you empty it, you can get it back."))
                } else {
                    Text(a.t("Se va con su disco y sus instantáneas. Mientras no vacíes la Papelera, la puedes recuperar.",
                             "It goes with its disk and snapshots. Until you empty the Trash, you can get it back."))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var hayPorRestaurar: Binding<Bool> {
        Binding(get: { porRestaurar != nil }, set: { visible in if !visible { porRestaurar = nil } })
    }

    private var hayPorBorrar: Binding<Bool> {
        Binding(get: { porBorrar != nil }, set: { visible in if !visible { porBorrar = nil } })
    }

    private func nombreNuevo() -> String {
        let formato = DateFormatter()
        formato.locale = Locale(identifier: ajustes.idioma == .es ? "es_MX" : "en_US")
        formato.dateFormat = "d MMM, HH:mm"
        return ajustes.t("Instantánea del ", "Snapshot of ") + formato.string(from: Date())
    }
}

struct FilaInstantanea: View {
    @EnvironmentObject var ajustes: Ajustes
    let instantanea: Instantanea
    let alRestaurar: () -> Void
    let alBorrar: () -> Void

    var body: some View {
        let a = ajustes
        let tema = a.tema
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(instantanea.nombre)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tema.texto)
                    .lineLimit(1)
                Text(instantanea.fecha.formatted(date: .abbreviated, time: .shortened))
                    .font(.system(size: 11))
                    .foregroundStyle(tema.textoSuave)
            }
            Spacer(minLength: 4)
            Button(a.t("Volver", "Restore"), action: alRestaurar)
                .buttonStyle(EstiloBotonConsola(tono: .normal))
            Button(a.t("Borrar", "Delete"), action: alBorrar)
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(tema.peligro)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.22)))
    }
}

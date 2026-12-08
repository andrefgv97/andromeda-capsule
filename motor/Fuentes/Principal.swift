import AppKit
import CKrun
import Darwin

/// El motor GPU de Andromeda Capsule: una app aparte, dentro de la principal (Contents/Helpers), que arranca una
/// cápsula con libkrun en vez de con Virtualization.framework, para que Linux tenga aceleración de GPU (Venus).
///
///   motor-gpu --disco <disco.img> --cpus N --memoria MB --ancho W --alto H [--nombre N] [--consola archivo]
///             [--candado archivo] [--idioma es|en] [--detallado] [--red] [--portapapeles]
///             [--compartida carpeta [--compartida-solo-lectura]] [--esclusa carpeta]
///   motor-gpu --comprobar      revisa que el motor y sus bibliotecas estén completos y sale
@main
enum PuntoDeEntrada {
    static var delegado: DelegadoMotor?

    static func main() {
        let argumentos = Array(CommandLine.arguments.dropFirst())
        if argumentos.first == "--comprobar" {
            exit(Comprobacion.ejecutar())
        }
        let opciones: Opciones
        do {
            opciones = try Opciones.leer(argumentos)
        } catch {
            Registro.escribir("\(error)")
            exit(Codigos.opciones)
        }
        signal(SIGPIPE, SIG_IGN)
        let app = NSApplication.shared
        let delegado = DelegadoMotor(opciones: opciones)
        PuntoDeEntrada.delegado = delegado
        app.delegate = delegado
        app.setActivationPolicy(.regular)
        app.run()
    }
}

final class DelegadoMotor: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let opciones: Opciones
    private var maquina: Maquina?
    private var ventana: NSWindow?
    private var vista: VistaMaquina?
    private var senales: [DispatchSourceSignal] = []
    private var apagandoDesde: Date?
    private var espera: Timer?
    private var alertaAbierta = false
    private var revisionArranque: Timer?

    init(opciones: Opciones) {
        self.opciones = opciones
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        construirMenu()
        guard CandadoDisco.tomar(opciones.candado) else {
            Registro.escribir("El disco ya está en uso por otra máquina.")
            avisarYSalir(t("Esta cápsula ya está encendida", "This capsule is already running"),
                         t("Otra máquina está usando su disco. Apágala antes de lanzarla con el motor GPU.",
                           "Another machine is using its disk. Shut it down before launching it with the GPU engine."),
                         codigo: Codigos.ocupada)
            return
        }

        let maquina = Maquina(opciones: opciones)
        do {
            try maquina.configurar()
        } catch {
            Registro.escribir("No pude armar la máquina: \(error)")
            avisarYSalir(t("No pude armar la máquina", "Couldn't set up the machine"), "\(error)", codigo: Codigos.falla)
            return
        }
        self.maquina = maquina

        let vista = VistaMaquina(video: maquina.video, teclado: maquina.teclado, tableta: maquina.tableta,
                                 mensaje: t("Encendiendo «\(opciones.nombre)» con el motor GPU…",
                                            "Starting “\(opciones.nombre)” with the GPU engine…"))
        let ventana = NSWindow(contentRect: NSRect(origin: .zero, size: tamanoInicial()),
                               styleMask: [.titled, .closable, .miniaturizable, .resizable],
                               backing: .buffered, defer: false)
        ventana.title = "\(opciones.nombre) · " + t("motor GPU (experimental)", "GPU engine (experimental)")
        ventana.contentView = vista
        ventana.contentAspectRatio = NSSize(width: opciones.ancho, height: opciones.alto)
        ventana.collectionBehavior.insert(.fullScreenPrimary)
        ventana.backgroundColor = .black
        ventana.acceptsMouseMovedEvents = true
        ventana.isReleasedWhenClosed = false
        ventana.delegate = self
        ventana.center()
        vista.alCambiarImagen = { [weak self] tamano, primera in
            self?.imagenCambio(tamano, primera: primera)
        }
        vista.esclusa = opciones.esclusa.map { URL(fileURLWithPath: $0, isDirectory: true) }
        if opciones.portapapeles {
            Portapapeles.compartido.arrancar()
        }
        self.vista = vista
        self.ventana = ventana
        ventana.makeKeyAndOrderFront(nil)
        ventana.makeFirstResponder(vista)
        NSApp.activate()

        escucharSenales()
        maquina.arrancar { [weak self] resultado in
            Registro.escribir("libkrun no pudo arrancar la máquina: \(FallaMotor.libkrun("krun_start_enter", resultado))")
            self?.avisarYSalir(t("No pude arrancar Linux", "Couldn't start Linux"),
                               "\(FallaMotor.libkrun("krun_start_enter", resultado))", codigo: Codigos.falla)
        }
        Registro.escribir("Arrancando «\(opciones.nombre)».")

        // Si en dos minutos Linux no ha mostrado nada, lo más probable es que su arranque no encuentre el disco.
        revisionArranque = Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { [weak self] _ in
            guard let self, let maquina = self.maquina, maquina.video.cuadrosRecibidos == 0 else { return }
            Registro.escribir("Dos minutos sin imagen de Linux.")
            self.vista?.mostrarMensaje(t(
                "Linux no ha mostrado nada en dos minutos. Si no preparaste esta cápsula para el motor GPU, fuérzala a apagarse, lánzala con el motor normal y sigue los pasos de «Preparar Linux» en Andromeda Capsule.",
                "Linux hasn't shown anything in two minutes. If you didn't prepare this capsule for the GPU engine, force it off, launch it with the normal engine and follow the “Prepare Linux” steps in Andromeda Capsule."))
        }
    }

    // MARK: - Ventana

    /// La ventana empieza con la resolución de Linux a 1:1 en pixeles, sin pasar del 90 % de la pantalla.
    private func tamanoInicial() -> NSSize {
        let pantalla = NSScreen.main
        let escala = pantalla?.backingScaleFactor ?? 2
        var ancho = CGFloat(opciones.ancho) / escala
        var alto = CGFloat(opciones.alto) / escala
        if let visible = pantalla?.visibleFrame {
            let factor = min(1, visible.width * 0.9 / ancho, visible.height * 0.9 / alto)
            ancho *= factor
            alto *= factor
        }
        return NSSize(width: max(ancho, 480), height: max(alto, 300))
    }

    private func imagenCambio(_ tamano: CGSize, primera: Bool) {
        revisionArranque?.invalidate()
        revisionArranque = nil
        if apagandoDesde == nil {
            vista?.mostrarMensaje(nil)
        }
        guard let ventana, tamano.width > 0, tamano.height > 0 else { return }
        ventana.contentAspectRatio = tamano
        if !ventana.styleMask.contains(.fullScreen) {
            // Misma anchura, alto según la nueva proporción.
            var marco = ventana.contentRect(forFrameRect: ventana.frame)
            let alto = marco.width * tamano.height / tamano.width
            marco.origin.y += marco.height - alto
            marco.size.height = alto
            ventana.setFrame(ventana.frameRect(forContentRect: marco), display: true, animate: false)
        }
        if primera {
            Registro.escribir("Primera imagen de Linux: \(Int(tamano.width))×\(Int(tamano.height)).")
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        apagar()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if maquina == nil {
            return .terminateNow
        }
        apagar()
        return .terminateCancel
    }

    // MARK: - Apagado

    /// Primero se le pide a Linux que se apague solo. Si no puede recibir la orden, o si no termina en un minuto,
    /// se ofrece forzar el apagado.
    func apagar() {
        guard let maquina else { exit(Codigos.apagado) }
        if apagandoDesde != nil {
            ofrecerForzar(t("Linux todavía se está apagando.", "Linux is still shutting down."))
            return
        }
        apagandoDesde = Date()
        if maquina.pedirApagado() {
            Registro.escribir("Se pidió a Linux que se apague.")
            vista?.mostrarMensaje(t("Apagando Linux…", "Shutting Linux down…"))
            espera = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in
                self?.ofrecerForzar(t("Linux no se ha apagado después de un minuto.", "Linux hasn't shut down after a minute."))
            }
        } else {
            apagandoDesde = nil
            ofrecerForzar(t("Este Linux no recibe la orden de apagado del motor. Lo mejor es apagarlo desde su propio menú.",
                            "This Linux doesn't receive the engine's shutdown request. It's best to shut it down from its own menu."))
        }
    }

    private func ofrecerForzar(_ motivo: String) {
        guard !alertaAbierta, let ventana else { return }
        alertaAbierta = true
        let alerta = NSAlert()
        alerta.alertStyle = .warning
        alerta.messageText = t("¿Forzar el apagado?", "Force it off?")
        alerta.informativeText = motivo + "\n\n" + t(
            "Forzarlo es como quitarle la corriente: lo que no se haya guardado dentro de Linux se pierde.",
            "Forcing it is like pulling the plug: anything not saved inside Linux is lost.")
        alerta.addButton(withTitle: t("Esperar", "Wait"))
        alerta.addButton(withTitle: t("Forzar apagado", "Force off"))
        alerta.beginSheetModal(for: ventana) { [weak self] respuesta in
            self?.alertaAbierta = false
            if respuesta == .alertSecondButtonReturn {
                Registro.escribir("Apagado forzado desde la ventana del motor.")
                exit(Codigos.forzado)
            }
        }
    }

    @objc func apagarDesdeMenu(_ sender: Any?) {
        apagar()
    }

    @objc func forzarDesdeMenu(_ sender: Any?) {
        ofrecerForzar(t("Linux sigue encendido.", "Linux is still running."))
    }

    /// La app principal pide el apagado con SIGTERM (o SIGINT); para forzarlo usa SIGKILL.
    private func escucharSenales() {
        for senal in [SIGTERM, SIGINT] {
            signal(senal, SIG_IGN)
            let fuente = DispatchSource.makeSignalSource(signal: senal, queue: .main)
            fuente.setEventHandler { [weak self] in
                Registro.escribir("La app pidió apagar Linux.")
                self?.apagar()
            }
            fuente.resume()
            senales.append(fuente)
        }
    }

    private func avisarYSalir(_ titulo: String, _ detalle: String, codigo: Int32) {
        NSApp.activate()
        let alerta = NSAlert()
        alerta.alertStyle = .critical
        alerta.messageText = titulo
        alerta.informativeText = detalle
        alerta.addButton(withTitle: t("Cerrar", "Close"))
        alerta.runModal()
        exit(codigo)
    }

    // MARK: - Menú

    private func construirMenu() {
        let principal = NSMenu()

        let elementoApp = NSMenuItem()
        let menuApp = NSMenu()
        menuApp.addItem(withTitle: t("Apagar Linux", "Shut Linux down"), action: #selector(apagarDesdeMenu(_:)), keyEquivalent: "")
        menuApp.addItem(withTitle: t("Forzar apagado…", "Force off…"), action: #selector(forzarDesdeMenu(_:)), keyEquivalent: "")
        menuApp.addItem(.separator())
        menuApp.addItem(withTitle: t("Ocultar", "Hide"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        elementoApp.submenu = menuApp
        principal.addItem(elementoApp)

        let elementoVentana = NSMenuItem()
        let menuVentana = NSMenu(title: t("Ventana", "Window"))
        let completa = menuVentana.addItem(withTitle: t("Pantalla completa", "Full screen"),
                                           action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        completa.keyEquivalentModifierMask = [.control, .command]
        menuVentana.addItem(withTitle: t("Minimizar", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        elementoVentana.submenu = menuVentana
        principal.addItem(elementoVentana)

        NSApp.mainMenu = principal
        NSApp.windowsMenu = menuVentana
    }
}

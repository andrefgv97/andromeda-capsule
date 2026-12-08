import AppKit
import Foundation

/// El motor GPU (experimental): arranca una cápsula con libkrun en vez de Virtualization.framework, para que
/// Linux tenga una tarjeta de video que lleve sus gráficos 3D (Vulkan, con Venus) a la GPU de la Mac.
/// Viaja dentro de la app, en Contents/Helpers/Motor GPU.app, y abre cada cápsula en su propia ventana.
/// Solo existe en Mac con Apple Silicon y macOS 15 o más nuevo.
final class MotorGPU: ObservableObject {
    static let compartido = MotorGPU()

    /// Cómo termina el motor (los mismos códigos de motor/Fuentes/Maquina.swift).
    enum Codigo {
        static let apagado: Int32 = 0
        static let forzado: Int32 = 3
        static let reinicio: Int32 = 7
        static let opciones: Int32 = 64
        static let falla: Int32 = 70
        static let ocupada: Int32 = 75
    }

    /// Una cápsula encendida con el motor GPU.
    final class Mision {
        let proceso: Process
        let inicio = Date()
        let registro: FileHandle?
        var apagando = false

        init(proceso: Process, registro: FileHandle?) {
            self.proceso = proceso
            self.registro = registro
        }
    }

    @Published private(set) var misiones: [UUID: Mision] = [:]
    /// Abre la hoja con los pasos para preparar Linux.
    @Published var mostrarPreparacion = false
    /// En la prueba automática de GitHub los mandos se enseñan aunque el motor no venga dentro de la app.
    @Published var muestra = false

    static var ejecutable: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Motor GPU.app/Contents/MacOS/motor-gpu")
    }

    /// Si esta Mac puede usar el motor GPU.
    static var disponible: Bool {
        #if arch(arm64)
        if #available(macOS 15, *) {
            return FileManager.default.isExecutableFile(atPath: ejecutable.path)
        }
        return false
        #else
        return false
        #endif
    }

    /// Si la app enseña los mandos del motor GPU.
    var visible: Bool { MotorGPU.disponible || muestra }

    func activa(_ id: UUID) -> Bool { misiones[id] != nil }
    func apagando(_ id: UUID) -> Bool { misiones[id]?.apagando ?? false }
    func inicio(_ id: UUID) -> Date? { misiones[id]?.inicio }

    static var carpetaRegistros: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Andromeda Capsule", isDirectory: true)
    }

    /// Lo que dice el motor (y libkrun) mientras corre la cápsula.
    static func registro(_ id: UUID) -> URL {
        carpetaRegistros.appendingPathComponent("motor-gpu-\(id.uuidString).log")
    }

    /// La consola de Linux (hvc0), por si algún día hace falta ver su arranque.
    static func consola(_ id: UUID) -> URL {
        carpetaRegistros.appendingPathComponent("consola-linux-\(id.uuidString).log")
    }

    // MARK: - Mandos

    func lanzar(_ control: ControladorCapsula) {
        let a = Ajustes.compartidos
        let config = control.config
        let id = config.id
        if activa(id) {
            traerAlFrente(id)
            return
        }
        guard MotorGPU.disponible else {
            control.aviso = a.t("El motor GPU solo funciona en Mac con Apple Silicon y macOS 15 o más nuevo.",
                                "The GPU engine only works on Apple silicon Macs with macOS 15 or later.")
            return
        }
        if control.estaActiva {
            control.aviso = a.t("Apaga la cápsula antes de lanzarla con el motor GPU.",
                                "Shut the capsule down before launching it with the GPU engine.")
            return
        }
        if control.desconectada {
            control.aviso = a.t("Conecta el disco de esta cápsula para lanzarla.", "Connect this capsule's disk to launch it.")
            return
        }
        if control.tieneEstadoGuardado {
            control.aviso = a.t("Esta cápsula está suspendida. Continúa la misión y apágala, o descarta el estado guardado, antes de usar el motor GPU.",
                                "This capsule is suspended. Continue the mission and shut it down, or discard the saved state, before using the GPU engine.")
            return
        }

        try? FileManager.default.createDirectory(at: MotorGPU.carpetaRegistros, withIntermediateDirectories: true)
        let rutaRegistro = MotorGPU.registro(id)
        if !FileManager.default.fileExists(atPath: rutaRegistro.path) {
            FileManager.default.createFile(atPath: rutaRegistro.path, contents: nil)
        }
        let registro = try? FileHandle(forWritingTo: rutaRegistro)
        _ = try? registro?.seekToEnd()
        let encabezado = "\n=== \(Date()) · Andromeda Capsule \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") · \(config.nombre) ===\n"
        registro?.write(encabezado.data(using: .utf8) ?? Data())

        var argumentos = [
            "--disco", Rutas.disco(id).path,
            "--cpus", "\(config.cpus)",
            "--memoria", "\(min(config.memoriaMB, 61440))",
            "--ancho", "\(config.anchoPantalla)",
            "--alto", "\(config.altoPantalla)",
            "--nombre", config.nombre,
            "--consola", MotorGPU.consola(id).path,
            "--candado", Rutas.candado(id).path,
            "--idioma", a.idioma.rawValue,
            // La red con gvproxy, que viaja dentro del motor: Linux sale a internet por la red de la Mac.
            "--red",
        ]
        // Copiar y pegar texto: el mismo spice-vdagent de Linux que con el motor de Apple.
        if config.portapapeles {
            argumentos.append("--portapapeles")
        }
        // Las mismas carpetas que con el motor de Apple, con las mismas etiquetas: lo que Linux ya monta sirve igual.
        if let ruta = config.rutaCompartida, !ruta.isEmpty {
            argumentos += ["--compartida", ruta]
            if config.compartidaSoloLectura {
                argumentos.append("--compartida-solo-lectura")
            }
        }
        if config.usaEsclusa, let esclusa = Esclusa.preparar(id) {
            argumentos += ["--esclusa", esclusa.path]
        }

        let proceso = Process()
        proceso.executableURL = MotorGPU.ejecutable
        proceso.arguments = argumentos
        proceso.standardInput = FileHandle.nullDevice
        if let registro {
            proceso.standardOutput = registro
            proceso.standardError = registro
        }
        proceso.terminationHandler = { [weak self, weak control] terminado in
            DispatchQueue.main.async {
                self?.termino(id, terminado, control)
            }
        }
        do {
            try proceso.run()
        } catch {
            try? registro?.close()
            control.aviso = a.t("No pude abrir el motor GPU: ", "Couldn't open the GPU engine: ") + error.localizedDescription
            return
        }
        control.aviso = nil
        control.objectWillChange.send()
        misiones[id] = Mision(proceso: proceso, registro: registro)
        Sonidos.reproducir(.quindarInicio)
    }

    /// Le pide a Linux que se apague solo (el motor lo recibe como SIGTERM).
    func apagar(_ id: UUID) {
        guard let mision = misiones[id], mision.proceso.isRunning else { return }
        mision.apagando = true
        objectWillChange.send()
        mision.proceso.terminate()
    }

    /// Le corta la corriente a la cápsula.
    func forzar(_ id: UUID) {
        guard let mision = misiones[id], mision.proceso.isRunning else { return }
        kill(mision.proceso.processIdentifier, SIGKILL)
    }

    func traerAlFrente(_ id: UUID) {
        guard let mision = misiones[id],
              let app = NSRunningApplication(processIdentifier: mision.proceso.processIdentifier) else { return }
        _ = app.activate(options: [])
    }

    func mostrarRegistro(_ id: UUID) {
        let ruta = MotorGPU.registro(id)
        if FileManager.default.fileExists(atPath: ruta.path) {
            NSWorkspace.shared.activateFileViewerSelecting([ruta])
        } else {
            NSWorkspace.shared.open(MotorGPU.carpetaRegistros)
        }
    }

    /// Solo para la prueba automática de GitHub (cuyas Mac no pueden arrancar máquinas virtuales): una misión de
    /// muestra, con un proceso que solo espera, para ver la consola en órbita y lo que pasa al abortarla.
    func simular(_ control: ControladorCapsula) {
        let id = control.config.id
        guard ModoPrueba.activo, misiones[id] == nil else { return }
        let proceso = Process()
        proceso.executableURL = URL(fileURLWithPath: "/bin/sleep")
        proceso.arguments = ["600"]
        proceso.terminationHandler = { [weak self, weak control] terminado in
            DispatchQueue.main.async {
                self?.termino(id, terminado, control)
            }
        }
        guard (try? proceso.run()) != nil else { return }
        control.objectWillChange.send()
        misiones[id] = Mision(proceso: proceso, registro: nil)
    }

    private func termino(_ id: UUID, _ proceso: Process, _ control: ControladorCapsula?) {
        let mision = misiones.removeValue(forKey: id)
        MotorGPU.cerrarRedHuerfana(proceso.processIdentifier)
        try? mision?.registro?.close()
        control?.objectWillChange.send()
        let a = Ajustes.compartidos
        let porSenal = proceso.terminationReason == .uncaughtSignal
        let codigo = proceso.terminationStatus
        let duracion = Date().timeIntervalSince(mision?.inicio ?? Date())

        if !porSenal && codigo == Codigo.reinicio, let control {
            // Linux se reinició: el motor termina y se vuelve a lanzar. Si se reinicia enseguida, algo anda mal.
            if duracion >= 15 {
                lanzar(control)
                return
            }
            control.aviso = a.t("Linux se reinició en cuanto arrancó con el motor GPU y no lo volví a lanzar. Revisa el registro del motor.",
                                "Linux restarted as soon as it booted on the GPU engine, so I didn't launch it again. Check the engine log.")
        } else if porSenal {
            control?.aviso = a.t("Se cortó la corriente de la cápsula (motor GPU).", "The capsule's power was cut (GPU engine).")
        } else {
            switch codigo {
            case Codigo.apagado:
                break
            case Codigo.forzado:
                control?.aviso = a.t("Se forzó el apagado desde la ventana del motor GPU.", "It was forced off from the GPU engine window.")
            case Codigo.ocupada:
                control?.aviso = a.t("El disco de esta cápsula ya estaba en uso por otra máquina.", "This capsule's disk was already in use by another machine.")
            default:
                control?.aviso = a.t("El motor GPU no pudo arrancar la cápsula (código \(codigo)). El detalle está en su registro.",
                                     "The GPU engine couldn't start the capsule (code \(codigo)). The details are in its log.")
            }
        }
        Sonidos.reproducir(.quindarFin)
    }

    // MARK: - La red (gvproxy)

    /// El motor arranca gvproxy y lo cierra al terminar. Si al motor lo cerraron de golpe (Abortar, por ejemplo),
    /// gvproxy se queda solo: aquí se cierra con el número que dejó anotado junto al del motor.
    static func cerrarRedHuerfana(_ pidMotor: Int32) {
        guard pidMotor > 0 else { return }
        let temporal = NSTemporaryDirectory() as NSString
        let base = temporal.appendingPathComponent("acg-\(pidMotor)-red")
        let archivoPID = base + ".pid"
        guard FileManager.default.fileExists(atPath: archivoPID) else { return }
        if let texto = try? String(contentsOfFile: archivoPID, encoding: .utf8),
           let pid = Int32(texto.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 1,
           nombreDeProceso(pid) == "gvproxy" {
            kill(pid, SIGTERM)
        }
        unlink(archivoPID)
        unlink(base + ".sock")
        unlink(temporal.appendingPathComponent("krun-net-\(pidMotor)-0.sock"))
    }

    /// Al abrir la app: cierra los gvproxy que quedaron de motores que ya no están (los de cápsulas que siguen
    /// encendidas en su ventana se respetan).
    static func limpiarRedesHuerfanas() {
        DispatchQueue.global(qos: .utility).async {
            let temporal = NSTemporaryDirectory()
            let nombres = (try? FileManager.default.contentsOfDirectory(atPath: temporal)) ?? []
            for nombre in nombres where nombre.hasPrefix("acg-") && nombre.hasSuffix("-red.pid") {
                guard let pidMotor = Int32(nombre.dropFirst(4).dropLast(8)) else { continue }
                if nombreDeProceso(pidMotor) == "motor-gpu" { continue }
                cerrarRedHuerfana(pidMotor)
            }
        }
    }

    /// El nombre corto de un proceso (el de su ejecutable), o nil si ya no existe.
    static func nombreDeProceso(_ pid: Int32) -> String? {
        var info = kinfo_proc()
        var tamano = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, UInt32(mib.count), &info, &tamano, nil, 0) == 0, tamano > 0 else { return nil }
        return withUnsafeBytes(of: info.kp_proc.p_comm) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

/// El candado del disco de una cápsula: el archivo motor.candado de su paquete, con flock. Cada motor lo toma
/// mientras usa el disco, para que nunca lo usen los dos a la vez (lo dañarían). El sistema lo suelta solo cuando
/// el proceso que lo tiene termina, aunque se cierre de golpe.
enum CandadoDisco {
    enum Resultado {
        case tomado(Int32)
        case ocupado
        /// No se pudo crear el archivo (por ejemplo, en un disco de solo lectura): se sigue sin candado.
        case sinArchivo
    }

    static func tomar(_ id: UUID) -> Resultado {
        let descriptor = open(Rutas.candado(id).path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else { return .sinArchivo }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            return .ocupado
        }
        return .tomado(descriptor)
    }

    static func soltar(_ descriptor: Int32) {
        guard descriptor >= 0 else { return }
        _ = flock(descriptor, LOCK_UN)
        close(descriptor)
    }

    /// Si otro proceso (el motor GPU) tiene el candado ahora mismo.
    static func ocupadoPorOtro(_ id: UUID) -> Bool {
        let ruta = Rutas.candado(id).path
        guard FileManager.default.fileExists(atPath: ruta) else { return false }
        let descriptor = open(ruta, O_RDWR | O_CLOEXEC)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        if flock(descriptor, LOCK_EX | LOCK_NB) == 0 {
            _ = flock(descriptor, LOCK_UN)
            return false
        }
        return true
    }
}

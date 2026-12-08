import AppKit
import CryptoKit
import Foundation

/// QEMU para las cápsulas de Windows 11 en Mac con Intel. No viene dentro de la app: la primera vez se descarga del
/// Release de la misma versión de la app, se revisa (tamaño, huella SHA-256 y firmas) y se guarda en
/// ~/Library/Application Support/Andromeda Capsule/Motores. Cada cápsula corre en la ventana propia de QEMU, con
/// el hipervisor de Apple (HVF), un TPM 2.0 (swtpm) y un firmware UEFI capaz de Secure Boot.
final class MotorQEMU: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let compartido = MotorQEMU()

    enum EstadoPaquete: Equatable {
        /// Esta Mac o esta compilación de la app no tienen paquete QEMU.
        case noDisponible
        case faltaDescargar
        case descargando(Double)
        case instalando
        case listo
        case falla(String)
    }

    struct InfoPaquete {
        let archivo: String
        let sha256: String
        let tamano: Int64
        let version: String
    }

    /// Una cápsula encendida con QEMU (y su TPM).
    final class Mision {
        let qemu: Process
        let tpm: Process?
        let inicio = Date()
        let registro: FileHandle?
        let socketQMP: String
        let socketTPM: String
        var apagando = false
        var forzada = false
        /// Guardando la memoria de Windows para suspender.
        var suspendiendo = false
        /// La memoria ya quedó guardada: QEMU se cierra y la cápsula queda suspendida.
        var suspendida = false
        /// Cargando la memoria guardada (QEMU arrancó con -incoming).
        var continuando = false

        init(qemu: Process, tpm: Process?, registro: FileHandle?, socketQMP: String, socketTPM: String) {
            self.qemu = qemu
            self.tpm = tpm
            self.registro = registro
            self.socketQMP = socketQMP
            self.socketTPM = socketTPM
        }
    }

    @Published private(set) var paquete: EstadoPaquete = .noDisponible
    @Published private(set) var misiones: [UUID: Mision] = [:]
    /// Cápsulas cuyo TPM ya arrancó y esperan a QEMU.
    @Published private(set) var arrancando: Set<UUID> = []
    /// En la prueba automática de GitHub (Mac con Apple Silicon, sin paquete) se enseñan los mandos de Windows.
    @Published var muestra = false

    private var sesion: URLSession?
    private var tarea: URLSessionDownloadTask?

    override init() {
        super.init()
        revisarPaquete()
    }

    // MARK: - El paquete

    /// Lo que la compilación de GitHub anotó en Info.plist: el paquete QEMU que va con esta versión de la app.
    static let info: InfoPaquete? = {
        // En Apple Silicon, el paquete para Windows de ARM (qemu-system-aarch64).
        let clave = MotorQEMU.esAppleSilicon ? "AndromedaQEMUArm" : "AndromedaQEMU"
        guard let datos = Bundle.main.object(forInfoDictionaryKey: clave) as? [String: Any],
              let archivo = datos["archivo"] as? String,
              let sha256 = datos["sha256"] as? String,
              let version = datos["version"] as? String else { return nil }
        let tamano = (datos["tamano"] as? NSNumber)?.int64Value ?? 0
        return InfoPaquete(archivo: archivo, sha256: sha256.lowercased(), tamano: tamano, version: version)
    }()

    static var esMacIntel: Bool {
        #if arch(x86_64)
        return true
        #else
        return false
        #endif
    }

    /// En Apple Silicon corre Windows 11 para ARM (experimental), con su propio paquete.
    static var esAppleSilicon: Bool { !esMacIntel }

    /// El paquete QEMU se compila en un Mac de GitHub con macOS 15 y algunas de sus bibliotecas de Homebrew piden
    /// macOS 15: en macOS 14, QEMU ni siquiera abriría.
    static let macOSSuficiente = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0))

    /// Si esta Mac puede correr cápsulas de Windows: macOS 15 o más nuevo, en Intel (Windows x64) o en Apple
    /// Silicon (Windows para ARM, si esta compilación trae su paquete).
    static var existeEnEstaMac: Bool { macOSSuficiente && (esMacIntel || MotorQEMU.info != nil) }

    /// Si la app enseña lo de Windows (en esta Mac, o en la prueba automática).
    var visible: Bool { MotorQEMU.existeEnEstaMac || muestra }

    /// QEMU va dentro de Windows.app (en el paquete), para tener nombre e ícono propios en el Dock.
    static let rutaQEMU = MotorQEMU.esAppleSilicon ? "Windows.app/Contents/MacOS/qemu-system-aarch64"
                                         : "Windows.app/Contents/MacOS/qemu-system-x86_64"
    /// El identificador de esa app: con él macOS sabe a qué app mostrarle F1–F12 en la Touch Bar.
    static let identificadorVentana = "com.andromedaphantom.capsule.windows"

    var listo: Bool { paquete == .listo }

    static var carpetaMotores: URL {
        Rutas.raiz.deletingLastPathComponent().appendingPathComponent("Motores", isDirectory: true)
    }

    static func carpeta(_ info: InfoPaquete) -> URL {
        carpetaMotores.appendingPathComponent("QEMU-\(info.version)", isDirectory: true)
    }

    /// La carpeta del paquete instalado. Con CAPSULE_QEMU=<carpeta> se puede probar un paquete armado a mano.
    var carpetaInstalada: URL? {
        if let propia = ProcessInfo.processInfo.environment["CAPSULE_QEMU"], !propia.isEmpty {
            return URL(fileURLWithPath: propia, isDirectory: true)
        }
        guard let info = MotorQEMU.info else { return nil }
        let carpeta = MotorQEMU.carpeta(info)
        return FileManager.default.isExecutableFile(atPath: carpeta.appendingPathComponent(MotorQEMU.rutaQEMU).path)
            ? carpeta : nil
    }

    /// Si en esta Mac quedó el QEMU de una versión anterior de la app (esta versión trae otro).
    var hayPaqueteAnterior: Bool {
        guard let info = MotorQEMU.info else { return false }
        let actual = MotorQEMU.carpeta(info).lastPathComponent
        let carpetas = (try? FileManager.default.contentsOfDirectory(atPath: MotorQEMU.carpetaMotores.path)) ?? []
        return carpetas.contains { $0.hasPrefix("QEMU-") && $0 != actual }
    }

    func revisarPaquete() {
        guard MotorQEMU.existeEnEstaMac else {
            paquete = .noDisponible
            return
        }
        if carpetaInstalada != nil {
            paquete = .listo
        } else if MotorQEMU.info == nil {
            paquete = .noDisponible
        } else {
            paquete = .faltaDescargar
        }
    }

    /// Por qué esta Mac no puede correr Windows con QEMU.
    static func textoRequisito(_ a: Ajustes) -> String {
        macOSSuficiente
            ? a.t("Esta compilación de la app no trae el paquete QEMU para esta Mac.", "This build of the app doesn't include the QEMU package for this Mac.")
            : a.t("Windows con QEMU necesita macOS 15 Sequoia o más nuevo.", "Windows on QEMU needs macOS 15 Sequoia or newer.")
    }

    /// Lo que pesa la descarga, para decirlo antes de empezar.
    var textoTamano: String {
        guard let tamano = MotorQEMU.info?.tamano, tamano > 0 else { return "" }
        return Formato.bytes(tamano)
    }

    // MARK: - Descargar

    func descargar() {
        let a = Ajustes.compartidos
        guard let info = MotorQEMU.info, MotorQEMU.existeEnEstaMac else { return }
        switch paquete {
        case .descargando, .instalando, .listo:
            return
        default:
            break
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard let url = URL(string: "https://github.com/andrefgv97/andromeda-capsule/releases/download/v\(version)/\(info.archivo)") else {
            paquete = .falla(a.t("No sé de dónde descargar QEMU.", "I don't know where to download QEMU from."))
            return
        }
        paquete = .descargando(0)
        let configuracion = URLSessionConfiguration.ephemeral
        configuracion.timeoutIntervalForRequest = 60
        configuracion.timeoutIntervalForResource = 3 * 3600
        let sesion = URLSession(configuration: configuracion, delegate: self, delegateQueue: nil)
        var peticion = URLRequest(url: url)
        peticion.setValue("AndromedaCapsule/\(version)", forHTTPHeaderField: "User-Agent")
        let tarea = sesion.downloadTask(with: peticion)
        self.sesion = sesion
        self.tarea = tarea
        tarea.resume()
    }

    func cancelarDescarga() {
        tarea?.cancel()
        sesion?.invalidateAndCancel()
        tarea = nil
        sesion = nil
        revisarPaquete()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : (MotorQEMU.info?.tamano ?? 0)
        guard total > 0 else { return }
        let fraccion = min(1, Double(totalBytesWritten) / Double(total))
        DispatchQueue.main.async {
            if case .descargando = self.paquete {
                self.paquete = .descargando(fraccion)
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let a = Ajustes.compartidos
        let codigo = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard codigo == 200, let info = MotorQEMU.info else {
            let mensaje = codigo == 404
                ? a.t("Esta versión de la app aún no tiene su paquete QEMU en GitHub.", "This version of the app doesn't have its QEMU package on GitHub yet.")
                : a.t("GitHub respondió \(codigo) al descargar QEMU.", "GitHub answered \(codigo) while downloading QEMU.")
            DispatchQueue.main.async { self.paquete = .falla(mensaje) }
            return
        }
        // El archivo temporal se borra en cuanto esta función regresa: se mueve antes.
        let zip = FileManager.default.temporaryDirectory.appendingPathComponent("andromeda-qemu-\(UUID().uuidString).zip")
        do {
            try FileManager.default.moveItem(at: location, to: zip)
        } catch {
            DispatchQueue.main.async { self.paquete = .falla(error.localizedDescription) }
            return
        }
        DispatchQueue.main.async { self.paquete = .instalando }
        DispatchQueue.global(qos: .userInitiated).async {
            let falla = MotorQEMU.instalar(zip: zip, info: info)
            try? FileManager.default.removeItem(at: zip)
            DispatchQueue.main.async {
                if let falla {
                    self.paquete = .falla(falla)
                } else {
                    self.revisarPaquete()
                }
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        let a = Ajustes.compartidos
        DispatchQueue.main.async {
            self.paquete = .falla(a.t("No pude descargar QEMU: ", "Couldn't download QEMU: ") + error.localizedDescription)
            self.sesion = nil
            self.tarea = nil
        }
    }

    /// Revisa el zip descargado y lo deja en su carpeta. Devuelve el problema, o nil si todo salió bien.
    private static func instalar(zip: URL, info: InfoPaquete) -> String? {
        let a = Ajustes.compartidos
        let fm = FileManager.default
        let revision = a.t("La descarga de QEMU no pasó la revisión, así que no la instalé.",
                           "The QEMU download didn't pass the check, so I didn't install it.")
        let tamano = ((try? fm.attributesOfItem(atPath: zip.path))?[.size] as? NSNumber)?.int64Value ?? -1
        guard info.tamano <= 0 || tamano == info.tamano else { return revision }
        guard let huella = huellaSHA256(zip), huella == info.sha256 else { return revision }

        let temporal = carpetaMotores.appendingPathComponent(".descarga-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: temporal) }
        do {
            try fm.createDirectory(at: temporal, withIntermediateDirectories: true)
        } catch {
            return error.localizedDescription
        }
        guard ejecutar("/usr/bin/ditto", ["-x", "-k", zip.path, temporal.path]) == 0 else { return revision }
        let extraida = temporal.appendingPathComponent("QEMU", isDirectory: true)
        for programa in [rutaQEMU, "bin/qemu-img", "bin/swtpm"] {
            guard fm.isExecutableFile(atPath: extraida.appendingPathComponent(programa).path) else { return revision }
        }
        // Windows.app se revisa entera (su programa, su Info.plist y su ícono); qemu-img y swtpm, cada uno.
        for firmado in ["Windows.app", "bin/qemu-img", "bin/swtpm"] {
            let ruta = extraida.appendingPathComponent(firmado).path
            guard ejecutar("/usr/bin/codesign", ["--verify", "--strict", "--deep", ruta]) == 0 else { return revision }
        }
        let destino = carpeta(info)
        do {
            if fm.fileExists(atPath: destino.path) {
                try fm.removeItem(at: destino)
            }
            try fm.moveItem(at: extraida, to: destino)
        } catch {
            return error.localizedDescription
        }
        // Los paquetes de versiones anteriores ya no hacen falta.
        let otros = (try? fm.contentsOfDirectory(at: carpetaMotores, includingPropertiesForKeys: nil)) ?? []
        for otro in otros where otro.lastPathComponent.hasPrefix("QEMU-") && otro.lastPathComponent != destino.lastPathComponent {
            try? fm.removeItem(at: otro)
        }
        return nil
    }

    static func huellaSHA256(_ url: URL) -> String? {
        guard let manejador = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? manejador.close() }
        var calculo = SHA256()
        while true {
            // Al llegar al final, read(upToCount:) devuelve nil (no un bloque vacío): eso es el fin, no un error.
            let bloque: Data?
            do {
                bloque = try manejador.read(upToCount: 1 << 20)
            } catch {
                return nil
            }
            guard let bloque, !bloque.isEmpty else { break }
            calculo.update(data: bloque)
        }
        return calculo.finalize().map { String(format: "%02x", $0) }.joined()
    }

    @discardableResult
    static func ejecutar(_ programa: String, _ argumentos: [String]) -> Int32 {
        let proceso = Process()
        proceso.executableURL = URL(fileURLWithPath: programa)
        proceso.arguments = argumentos
        proceso.standardInput = FileHandle.nullDevice
        proceso.standardOutput = FileHandle.nullDevice
        proceso.standardError = FileHandle.nullDevice
        do {
            try proceso.run()
        } catch {
            return -1
        }
        proceso.waitUntilExit()
        return proceso.terminationStatus
    }

    // MARK: - Misiones

    func activa(_ id: UUID) -> Bool { misiones[id] != nil || arrancando.contains(id) }
    func apagando(_ id: UUID) -> Bool { misiones[id]?.apagando ?? false }
    func suspendiendo(_ id: UUID) -> Bool { misiones[id]?.suspendiendo ?? false }
    func continuando(_ id: UUID) -> Bool { misiones[id]?.continuando ?? false }
    func inicio(_ id: UUID) -> Date? { misiones[id]?.inicio }

    static var carpetaRegistros: URL { MotorGPU.carpetaRegistros }

    static func registro(_ id: UUID) -> URL {
        carpetaRegistros.appendingPathComponent("qemu-\(id.uuidString).log")
    }

    func lanzar(_ control: ControladorCapsula) {
        let a = Ajustes.compartidos
        let config = control.config
        let id = config.id
        if activa(id) {
            traerAlFrente(id)
            return
        }
        guard MotorQEMU.existeEnEstaMac else {
            control.aviso = MotorQEMU.textoRequisito(a)
            return
        }
        guard let carpeta = carpetaInstalada else {
            control.aviso = a.t("Primero descarga QEMU: está en la lista de prevuelo.", "Download QEMU first: it's in the pre-flight checklist.")
            return
        }
        if control.desconectada {
            control.aviso = a.t("Conecta el disco de esta cápsula para lanzarla.", "Connect this capsule's disk to launch it.")
            return
        }
        // Un Windows x64 no arranca en la Mac con Apple Silicon (ni uno para ARM en Intel).
        if config.arquitecturaWindows != Limites.arquitectura {
            control.aviso = config.esWindowsARM
                ? a.t("Esta cápsula tiene Windows para ARM: solo arranca en una Mac con Apple Silicon.",
                      "This capsule has Windows for ARM: it only boots on an Apple silicon Mac.")
                : a.t("Esta cápsula tiene Windows para PC (x64): solo arranca en una Mac con Intel.",
                      "This capsule has Windows for PCs (x64): it only boots on an Intel Mac.")
            return
        }

        let fm = FileManager.default
        // Las variables UEFI de la cápsula (empiezan vacías: Secure Boot disponible pero apagado) y el estado del TPM.
        let variables = Rutas.variablesUEFI(id)
        let carpetaTPM = Rutas.tpm(id)
        do {
            if !fm.fileExists(atPath: variables.path) {
                let plantilla = config.esWindowsARM ? "share/aavmf/AAVMF_VARS.fd" : "share/ovmf/OVMF_VARS_4M.fd"
                try fm.copyItem(at: carpeta.appendingPathComponent(plantilla), to: variables)
            }
            try fm.createDirectory(at: carpetaTPM, withIntermediateDirectories: true)
            try fm.createDirectory(at: MotorQEMU.carpetaRegistros, withIntermediateDirectories: true)
        } catch {
            control.aviso = a.t("No pude preparar la cápsula: ", "Couldn't prepare the capsule: ") + error.localizedDescription
            return
        }

        let rutaRegistro = MotorQEMU.registro(id)
        if !fm.fileExists(atPath: rutaRegistro.path) {
            fm.createFile(atPath: rutaRegistro.path, contents: nil)
        }
        let registro = try? FileHandle(forWritingTo: rutaRegistro)
        _ = try? registro?.seekToEnd()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        registro?.write("\n=== \(Date()) · Andromeda Capsule \(version) · \(config.nombre) ===\n".data(using: .utf8) ?? Data())

        // Los sockets van en la carpeta temporal: macOS no acepta rutas de socket de más de 104 caracteres.
        let corto = String(id.uuidString.prefix(8)).lowercased()
        let socketTPM = fm.temporaryDirectory.appendingPathComponent("acq-\(corto)-tpm.sock").path
        let socketQMP = fm.temporaryDirectory.appendingPathComponent("acq-\(corto)-qmp.sock").path
        try? fm.removeItem(atPath: socketTPM)
        try? fm.removeItem(atPath: socketQMP)

        // swtpm separa sus opciones con comas y no deja escribirlas dentro de una ruta: si la carpeta de la cápsula
        // lleva una (en su nombre, por ejemplo), swtpm recibe un atajo sin comas en la carpeta temporal.
        var rutaTPM = carpetaTPM.path
        if rutaTPM.contains(",") {
            let atajo = fm.temporaryDirectory.appendingPathComponent("acq-\(corto)-estado").path
            try? fm.removeItem(atPath: atajo)
            if (try? fm.createSymbolicLink(atPath: atajo, withDestinationPath: rutaTPM)) != nil {
                rutaTPM = atajo
            }
        }

        let tpm = Process()
        tpm.executableURL = carpeta.appendingPathComponent("bin/swtpm")
        tpm.arguments = ["socket", "--tpm2", "--tpmstate", "dir=\(rutaTPM)",
                         "--ctrl", "type=unixio,path=\(socketTPM)", "--terminate"]
        tpm.standardInput = FileHandle.nullDevice
        if let registro {
            tpm.standardOutput = registro
            tpm.standardError = registro
        }
        do {
            try tpm.run()
        } catch {
            try? registro?.close()
            control.aviso = a.t("No pude abrir el TPM de la cápsula: ", "Couldn't start the capsule's TPM: ") + error.localizedDescription
            return
        }
        arrancando.insert(id)
        control.aviso = nil
        control.objectWillChange.send()

        // QEMU se conecta al TPM al arrancar: primero se espera a que exista su socket (unos segundos como mucho).
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak control] in
            var listo = false
            for _ in 0..<100 {
                if fm.fileExists(atPath: socketTPM) {
                    listo = true
                    break
                }
                usleep(50_000)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.arrancando.remove(id)
                guard let control, listo, tpm.isRunning else {
                    tpm.terminate()
                    try? registro?.close()
                    control?.aviso = a.t("El TPM de la cápsula no arrancó. El detalle está en el registro.",
                                         "The capsule's TPM didn't start. The details are in the log.")
                    control?.objectWillChange.send()
                    return
                }
                self.arrancarQEMU(control, carpeta: carpeta, tpm: tpm, registro: registro, socketTPM: socketTPM, socketQMP: socketQMP)
            }
        }
    }

    private func arrancarQEMU(_ control: ControladorCapsula, carpeta: URL, tpm: Process, registro: FileHandle?,
                              socketTPM: String, socketQMP: String) {
        let a = Ajustes.compartidos
        let config = control.config
        let id = config.id
        let qemu = Process()
        qemu.executableURL = carpeta.appendingPathComponent(MotorQEMU.rutaQEMU)
        let controladores = config.usaDiscoControladores ? ControladoresWindows.compartido.iso : nil
        // Una misión suspendida: QEMU arranca esperando la memoria guardada y, al cargarla, Windows sigue solo.
        let estado = Rutas.estadoQEMU(id)
        let continuar = config.puedeSuspenderWindows && FileManager.default.fileExists(atPath: estado.path)
        qemu.arguments = MotorQEMU.argumentos(config, carpeta: carpeta, socketTPM: socketTPM, socketQMP: socketQMP,
                                              controladores: controladores, continuar: continuar)
        qemu.standardInput = FileHandle.nullDevice
        if let registro {
            qemu.standardOutput = registro
            qemu.standardError = registro
            let programa = URL(fileURLWithPath: MotorQEMU.rutaQEMU).lastPathComponent
            registro.write((programa + " " + (qemu.arguments ?? []).joined(separator: " ") + "\n").data(using: .utf8) ?? Data())
        }
        qemu.terminationHandler = { [weak self, weak control] terminado in
            DispatchQueue.main.async {
                self?.termino(id, terminado, control)
            }
        }
        do {
            try qemu.run()
        } catch {
            tpm.terminate()
            try? registro?.close()
            control.aviso = a.t("No pude abrir QEMU: ", "Couldn't open QEMU: ") + error.localizedDescription
            control.objectWillChange.send()
            return
        }
        let mision = Mision(qemu: qemu, tpm: tpm, registro: registro, socketQMP: socketQMP, socketTPM: socketTPM)
        mision.continuando = continuar
        misiones[id] = mision
        control.objectWillChange.send()
        Sonidos.reproducir(.quindarInicio)

        if continuar {
            DispatchQueue.global(qos: .userInitiated).async { [weak self, weak control] in
                let falla = QMP.cargarMemoria(socketQMP, archivo: estado.path)
                DispatchQueue.main.async {
                    guard let self, let mision = self.misiones[id], mision.qemu.isRunning else { return }
                    mision.continuando = false
                    self.objectWillChange.send()
                    if let falla {
                        control?.aviso = a.t("QEMU no pudo cargar la memoria guardada de Windows (\(falla)). Si vuelve a pasar, descarta el estado guardado para arrancar desde cero.",
                                             "QEMU couldn't load Windows's saved memory (\(falla)). If it happens again, discard the saved state to boot from scratch.")
                    } else {
                        // Windows ya sigue: la memoria guardada no se vuelve a usar.
                        try? FileManager.default.removeItem(at: Rutas.estadoQEMU(id))
                        try? FileManager.default.removeItem(at: Rutas.estadoQEMUInfo(id))
                    }
                    control?.objectWillChange.send()
                }
            }
            return
        }

        // Con la ISO puesta y el disco vacío, el DVD de Windows pide «Press any key to boot from CD or DVD»: la app
        // aprieta Enter por ti durante los primeros segundos.
        if let iso = config.rutaISO, !iso.isEmpty, MotorQEMU.discoVacio(Rutas.disco(id)) {
            QMP.mandar(socketQMP, Array(repeating: QMP.tecla("ret"), count: 36), pausa: 0.5, esperaInicial: 2)
        }
    }

    /// Guarda la memoria de Windows en el paquete de la cápsula y cierra QEMU, como Suspender en Apple Silicon. Al
    /// lanzarla otra vez, QEMU la carga y Windows sigue donde estaba. Solo en cápsulas con disco SATA.
    func suspender(_ control: ControladorCapsula) {
        let a = Ajustes.compartidos
        let id = control.config.id
        guard control.config.puedeSuspenderWindows, let mision = misiones[id], mision.qemu.isRunning,
              !mision.suspendiendo, !mision.apagando, !mision.continuando else { return }
        mision.suspendiendo = true
        objectWillChange.send()
        let estado = Rutas.estadoQEMU(id)
        try? FileManager.default.removeItem(at: estado)
        let socket = mision.socketQMP
        let version = MotorQEMU.info?.version ?? ""
        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak control] in
            let falla = QMP.guardarMemoria(socket, archivo: estado.path)
            DispatchQueue.main.async {
                if let falla {
                    // Un archivo a medias no sirve: se borra, y Windows sigue encendido (si QEMU sigue en pie).
                    try? FileManager.default.removeItem(at: estado)
                    if let self, let mision = self.misiones[id] {
                        mision.suspendiendo = false
                        self.objectWillChange.send()
                    }
                    control?.aviso = a.t("No pude suspender Windows: \(falla).", "Couldn't suspend Windows: \(falla).")
                    control?.objectWillChange.send()
                    return
                }
                guard let self, let mision = self.misiones[id] else { return }
                // Con la memoria guardada, QEMU se cierra; al terminar, la cápsula queda suspendida.
                let info: [String: Any] = ["paquete": version, "maquina": MotorQEMU.maquina, "fecha": Date().timeIntervalSince1970]
                if let datos = try? JSONSerialization.data(withJSONObject: info) {
                    try? datos.write(to: Rutas.estadoQEMUInfo(id), options: .atomic)
                }
                mision.suspendida = true
                QMP.mandar(socket, [["execute": "quit"]])
            }
        }
    }

    /// El tipo de máquina, fijo: una memoria suspendida solo se carga en el mismo. Si algún día cambia la versión de
    /// QEMU, este tipo sigue existiendo (QEMU conserva los anteriores) y las cápsulas siguen viendo el mismo equipo.
    static let maquina = "pc-q35-10.2"

    /// Los argumentos de QEMU para una cápsula de Windows 11 con lo que Windows trae de fábrica: disco NVMe o SATA,
    /// red e1000e, USB con tableta, sonido HDA, TPM 2.0 y video virtio-vga (VGA de fábrica; con los controladores
    /// virtio de Windows, también cambia de resolución). `continuar`: QEMU espera la memoria guardada (-incoming).
    static func argumentos(_ config: ConfigCapsula, carpeta: URL, socketTPM: String, socketQMP: String,
                           controladores: URL? = nil, continuar: Bool = false) -> [String] {
        if config.esWindowsARM {
            return argumentosARM(config, carpeta: carpeta, socketTPM: socketTPM, socketQMP: socketQMP,
                                 controladores: controladores)
        }
        // En las opciones de QEMU, una coma dentro de un valor se escribe doble.
        func valor(_ texto: String) -> String { texto.replacingOccurrences(of: ",", with: ",,") }
        let id = config.id
        var lista: [String] = [
            "-name", valor(config.nombre),
            "-L", carpeta.appendingPathComponent("share/qemu").path,
            "-machine", "\(maquina),smm=off,hpet=off",
            "-accel", "hvf",
            // QEMU no guarda el estado de una CPU con TSC invariante: las cápsulas que se suspenden no lo tienen.
            "-cpu", config.puedeSuspenderWindows ? "host,-invtsc" : "host",
            "-smp", "\(max(1, config.cpus))",
            "-m", "\(max(1024, config.memoriaMB))M",
            "-rtc", "base=localtime",
            "-drive", "if=pflash,format=raw,unit=0,readonly=on,file=" + valor(carpeta.appendingPathComponent("share/ovmf/OVMF_CODE_4M.fd").path),
            "-drive", "if=pflash,format=raw,unit=1,file=" + valor(Rutas.variablesUEFI(id).path),
            "-drive", "if=none,id=disco,format=raw,discard=unmap,detect-zeroes=unmap,file=" + valor(Rutas.disco(id).path),
            // NVMe no se puede suspender en QEMU; SATA (AHCI) sí, y Windows lo trae de fábrica. rotation_rate=1 le dice
            // que es un SSD (así recorta el espacio libre).
            "-device", config.interfazDiscoReal == .sata
                ? "ide-hd,drive=disco,bus=ide.2,serial=andromeda,rotation_rate=1,bootindex=1"
                : "nvme,drive=disco,serial=andromeda,bootindex=1",
            "-netdev", "user,id=red",
            "-device", "e1000e,netdev=red,mac=\(config.direccionMAC),romfile=",
            "-device", "qemu-xhci,id=xhci",
            "-device", "usb-tablet,bus=xhci.0",
            "-device", "virtio-vga,xres=\(config.anchoPantalla),yres=\(config.altoPantalla)",
            "-chardev", "socket,id=chrtpm,path=" + valor(socketTPM),
            "-tpmdev", "emulator,id=tpm0,chardev=chrtpm",
            "-device", "tpm-tis,tpmdev=tpm0",
            "-global", "ICH9-LPC.disable_s3=1",
            "-global", "ICH9-LPC.disable_s4=1",
            "-qmp", "unix:" + valor(socketQMP) + ",server=on,wait=off",
            "-display", "cocoa,zoom-to-fit=on",
        ]
        if let iso = config.rutaISO, !iso.isEmpty {
            lista += [
                "-drive", "if=none,id=dvd,format=raw,media=cdrom,readonly=on,file=" + valor(iso),
                "-device", "ide-cd,drive=dvd,bus=ide.0,bootindex=0",
            ]
        }
        // El disco de controladores virtio-win, como un segundo CD (no arranca: solo se abre desde Windows).
        if let controladores {
            lista += [
                "-drive", "if=none,id=controladores,format=raw,media=cdrom,readonly=on,file=" + valor(controladores.path),
                "-device", "ide-cd,drive=controladores,bus=ide.1",
            ]
        }
        if config.audio {
            lista += [
                "-audiodev", "coreaudio,id=sonido",
                "-device", "ich9-intel-hda",
                "-device", "hda-output,audiodev=sonido",
            ]
        }
        // Copiar y pegar texto: qemu-vdagent comparte el portapapeles de la ventana de QEMU (el de la Mac) con el
        // agente SPICE de Windows (viene en virtio-win-guest-tools), por el puerto com.redhat.spice.0.
        if config.portapapeles {
            lista += [
                "-device", "virtio-serial-pci,id=serie",
                "-chardev", "qemu-vdagent,id=vdagent,name=vdagent,clipboard=on,mouse=off",
                "-device", "virtserialport,bus=serie.0,chardev=vdagent,name=com.redhat.spice.0",
            ]
        }
        if continuar {
            lista += ["-incoming", "defer"]
        }
        return lista
    }

    /// Windows 11 para ARM (Apple Silicon): la máquina «virt» con el hipervisor de Apple, el firmware AAVMF, disco
    /// NVMe, teclado, tableta y sonido USB (Windows los reconoce solo), la pantalla del firmware (ramfb: Windows la usa
    /// sin controladores, a la resolución del firmware), los CD por USB y la red virtio, que necesita el controlador
    /// NetKVM para ARM64 de virtio-win. (La tarjeta de red USB de QEMU no sirve: Windows para ARM no trae su
    /// controlador RNDIS.)
    static func argumentosARM(_ config: ConfigCapsula, carpeta: URL, socketTPM: String, socketQMP: String,
                              controladores: URL?) -> [String] {
        func valor(_ texto: String) -> String { texto.replacingOccurrences(of: ",", with: ",,") }
        let id = config.id
        var lista: [String] = [
            "-name", valor(config.nombre),
            "-L", carpeta.appendingPathComponent("share/qemu").path,
            "-machine", "virt,gic-version=3",
            "-accel", "hvf",
            "-cpu", "host",
            "-smp", "\(max(1, config.cpus))",
            "-m", "\(max(1024, config.memoriaMB))M",
            "-rtc", "base=localtime",
            "-drive", "if=pflash,format=raw,unit=0,readonly=on,file=" + valor(carpeta.appendingPathComponent("share/aavmf/AAVMF_CODE.fd").path),
            "-drive", "if=pflash,format=raw,unit=1,file=" + valor(Rutas.variablesUEFI(id).path),
            "-drive", "if=none,id=disco,format=raw,discard=unmap,detect-zeroes=unmap,file=" + valor(Rutas.disco(id).path),
            "-device", "nvme,drive=disco,serial=andromeda,bootindex=1",
            "-device", "qemu-xhci,id=xhci",
            "-device", "usb-kbd,bus=xhci.0",
            "-device", "usb-tablet,bus=xhci.0",
            "-device", "ramfb",
            "-netdev", "user,id=red",
            "-device", "virtio-net-pci,netdev=red,mac=\(config.direccionMAC),romfile=",
            "-chardev", "socket,id=chrtpm,path=" + valor(socketTPM),
            "-tpmdev", "emulator,id=tpm0,chardev=chrtpm",
            "-device", "tpm-tis-device,tpmdev=tpm0",
            "-qmp", "unix:" + valor(socketQMP) + ",server=on,wait=off",
            "-display", "cocoa,zoom-to-fit=on",
        ]
        if let iso = config.rutaISO, !iso.isEmpty {
            lista += [
                "-drive", "if=none,id=dvd,format=raw,media=cdrom,readonly=on,file=" + valor(iso),
                "-device", "usb-storage,drive=dvd,bus=xhci.0,removable=on,bootindex=0",
            ]
        }
        if let controladores {
            lista += [
                "-drive", "if=none,id=controladores,format=raw,media=cdrom,readonly=on,file=" + valor(controladores.path),
                "-device", "usb-storage,drive=controladores,bus=xhci.0,removable=on",
            ]
        }
        if config.audio {
            // Sonido USB (UAC1): Windows para ARM lo reconoce sin controladores.
            lista += [
                "-audiodev", "coreaudio,id=sonido,out.frequency=48000",
                "-device", "usb-audio,audiodev=sonido,bus=xhci.0",
            ]
        }
        if config.portapapeles {
            lista += [
                "-device", "virtio-serial-pci,id=serie",
                "-chardev", "qemu-vdagent,id=vdagent,name=vdagent,clipboard=on,mouse=off",
                "-device", "virtserialport,bus=serie.0,chardev=vdagent,name=com.redhat.spice.0",
            ]
        }
        return lista
    }

    /// Si el disco no tiene nada todavía (ni siquiera una tabla de particiones).
    static func discoVacio(_ disco: URL) -> Bool {
        guard let manejador = try? FileHandle(forReadingFrom: disco) else { return false }
        defer { try? manejador.close() }
        guard let inicio = try? manejador.read(upToCount: 1 << 20) else { return false }
        return inicio.allSatisfy { $0 == 0 }
    }

    /// Le pide a Windows que se apague solo, como el botón de encendido de una PC.
    func apagar(_ id: UUID) {
        guard let mision = misiones[id], mision.qemu.isRunning else { return }
        mision.apagando = true
        objectWillChange.send()
        QMP.mandar(mision.socketQMP, [["execute": "system_powerdown"]]) { [weak self] bien in
            guard !bien, let self, let mision = self.misiones[id] else { return }
            mision.apagando = false
            self.objectWillChange.send()
        }
    }

    /// Le corta la corriente a la cápsula: QEMU se cierra al momento (como desenchufar la PC).
    func forzar(_ id: UUID) {
        guard let mision = misiones[id], mision.qemu.isRunning else { return }
        mision.forzada = true
        mision.qemu.terminate()
    }

    func traerAlFrente(_ id: UUID) {
        guard let mision = misiones[id],
              let app = NSRunningApplication(processIdentifier: mision.qemu.processIdentifier) else { return }
        _ = app.activate(options: [])
    }

    func mostrarRegistro(_ id: UUID) {
        let ruta = MotorQEMU.registro(id)
        if FileManager.default.fileExists(atPath: ruta.path) {
            NSWorkspace.shared.activateFileViewerSelecting([ruta])
        } else {
            NSWorkspace.shared.open(MotorQEMU.carpetaRegistros)
        }
    }

    /// Solo para la prueba automática de GitHub: el paquete en el estado que se quiera fotografiar.
    func simularPaquete(_ estado: EstadoPaquete) {
        guard ModoPrueba.activo else { return }
        paquete = estado
    }

    /// Solo para la prueba automática de GitHub: una misión de muestra (un proceso que solo espera).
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
        misiones[id] = Mision(qemu: proceso, tpm: nil, registro: nil, socketQMP: "", socketTPM: "")
    }

    private func termino(_ id: UUID, _ proceso: Process, _ control: ControladorCapsula?) {
        let mision = misiones.removeValue(forKey: id)
        if let tpm = mision?.tpm, tpm.isRunning {
            tpm.terminate()
        }
        try? mision?.registro?.close()
        if let mision {
            try? FileManager.default.removeItem(atPath: mision.socketQMP)
            try? FileManager.default.removeItem(atPath: mision.socketTPM)
        }
        control?.objectWillChange.send()
        let a = Ajustes.compartidos
        if mision?.suspendida == true {
            // La memoria quedó en el paquete: «Continuar misión» la carga.
            control?.aviso = nil
        } else if mision?.forzada == true || proceso.terminationReason == .uncaughtSignal {
            control?.aviso = a.t("Se cortó la corriente de la cápsula (QEMU).", "The capsule's power was cut (QEMU).")
        } else if mision?.continuando == true {
            control?.aviso = a.t("QEMU no pudo cargar la memoria guardada de Windows. El detalle está en su registro; si vuelve a pasar, descarta el estado guardado para arrancar desde cero.",
                                 "QEMU couldn't load Windows's saved memory. The details are in its log; if it happens again, discard the saved state to boot from scratch.")
        } else if proceso.terminationStatus != 0 {
            control?.aviso = a.t("QEMU no pudo arrancar la cápsula o se cerró con un error (código \(proceso.terminationStatus)). El detalle está en su registro.",
                                 "QEMU couldn't start the capsule or quit with an error (code \(proceso.terminationStatus)). The details are in its log.")
        }
        Sonidos.reproducir(.quindarFin)
    }
}

/// Un cliente mínimo del protocolo QMP de QEMU (JSON por un socket Unix): para apagar y para apretar teclas.
enum QMP {
    static func tecla(_ codigo: String) -> [String: Any] {
        ["execute": "send-key", "arguments": ["keys": [["type": "qcode", "data": codigo]]]]
    }

    /// Manda los comandos en orden, fuera del hilo principal. Si QEMU aún no abre su socket, lo reintenta unos segundos.
    static func mandar(_ ruta: String, _ comandos: [[String: Any]], pausa: Double = 0, esperaInicial: Double = 0,
                       alTerminar: ((Bool) -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async {
            if esperaInicial > 0 { usleep(useconds_t(esperaInicial * 1_000_000)) }
            var bien = false
            for _ in 0..<20 {
                if let resultado = intentar(ruta, comandos, pausa: pausa) {
                    bien = resultado
                    break
                }
                usleep(250_000)
            }
            if let alTerminar {
                DispatchQueue.main.async { alTerminar(bien) }
            }
        }
    }

    /// Abre el socket de QMP (con 5 segundos de espera por lectura). nil si QEMU todavía no lo abre.
    fileprivate static func conectar(_ ruta: String) -> Int32? {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return nil }
        var direccion = sockaddr_un()
        direccion.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(ruta.utf8)
        let capacidad = MemoryLayout.size(ofValue: direccion.sun_path)
        guard !bytes.isEmpty, bytes.count < capacidad else {
            close(descriptor)
            return nil
        }
        withUnsafeMutableBytes(of: &direccion.sun_path) { espacio in
            for (indice, byte) in bytes.enumerated() {
                espacio[indice] = byte
            }
            espacio[bytes.count] = 0
        }
        direccion.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let conectado = withUnsafePointer(to: &direccion) { puntero in
            puntero.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard conectado == 0 else {
            close(descriptor)
            return nil
        }
        var espera = timeval(tv_sec: 5, tv_usec: 0)
        _ = setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &espera, socklen_t(MemoryLayout<timeval>.size))
        return descriptor
    }

    /// nil si no se pudo conectar (para reintentar); true o false según QEMU aceptó los comandos.
    private static func intentar(_ ruta: String, _ comandos: [[String: Any]], pausa: Double) -> Bool? {
        guard let descriptor = conectar(ruta) else { return nil }
        defer { close(descriptor) }
        var lector = LectorLineas(descriptor: descriptor)
        // QEMU saluda con una línea {"QMP": …}; luego hay que pedir el modo de comandos.
        guard lector.siguiente() != nil else { return false }
        for (indice, comando) in ([["execute": "qmp_capabilities"]] + comandos).enumerated() {
            if indice > 1 && pausa > 0 { usleep(useconds_t(pausa * 1_000_000)) }
            guard var datos = try? JSONSerialization.data(withJSONObject: comando) else { return false }
            datos.append(0x0A)
            let escritos = datos.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
            guard escritos == datos.count else { return false }
            // La respuesta es la primera línea con "return" o "error"; los eventos se saltan.
            var respondio = false
            while let linea = lector.siguiente() {
                if linea.contains("\"return\"") {
                    respondio = true
                    break
                }
                if linea.contains("\"error\"") { return false }
            }
            guard respondio else { return false }
        }
        return true
    }

    // MARK: - Suspender y continuar

    /// El archivo de la memoria, como canal de migración de QEMU (así una coma o un espacio en la ruta no estorban).
    private static func canal(_ archivo: String) -> [String: Any] {
        ["channel-type": "main", "addr": ["transport": "file", "filename": archivo, "offset": 0]]
    }

    /// Detiene Windows y guarda su memoria en `archivo`. nil si quedó guardada (QEMU queda detenido, listo para
    /// cerrarse); si no, el motivo, y Windows sigue.
    static func guardarMemoria(_ ruta: String, archivo: String) -> String? {
        guard let sesion = Sesion.abrir(ruta, intentos: 12) else { return "QEMU no contesta" }
        guard sesion.ejecutar(["execute": "stop"]) != nil else { return sesion.error }
        guard sesion.ejecutar(["execute": "migrate", "arguments": ["channels": [canal(archivo)]]]) != nil else {
            let motivo = sesion.error
            _ = sesion.ejecutar(["execute": "cont"])
            return motivo
        }
        let limite = Date().addingTimeInterval(30 * 60)
        while Date() < limite {
            usleep(250_000)
            guard let info = sesion.ejecutar(["execute": "query-migrate"], espera: 120) as? [String: Any] else {
                return sesion.error
            }
            switch info["status"] as? String ?? "" {
            case "completed":
                return nil
            case "failed", "cancelled":
                _ = sesion.ejecutar(["execute": "cont"])
                return info["error-desc"] as? String ?? "migración fallida"
            default:
                continue
            }
        }
        _ = sesion.ejecutar(["execute": "migrate_cancel"])
        _ = sesion.ejecutar(["execute": "cont"])
        return "tardó demasiado"
    }

    /// QEMU arrancó con -incoming defer: le da el archivo con la memoria y espera a que Windows siga. nil si siguió.
    static func cargarMemoria(_ ruta: String, archivo: String) -> String? {
        guard let sesion = Sesion.abrir(ruta, intentos: 60) else { return "QEMU no contesta" }
        guard sesion.ejecutar(["execute": "migrate-incoming", "arguments": ["channels": [canal(archivo)]]]) != nil else {
            return sesion.error
        }
        let limite = Date().addingTimeInterval(30 * 60)
        while Date() < limite {
            usleep(250_000)
            // Mientras lee el archivo, QEMU puede tardar en contestar: se le espera.
            guard let info = sesion.ejecutar(["execute": "query-migrate"], espera: 600) as? [String: Any] else {
                return sesion.error
            }
            switch info["status"] as? String ?? "" {
            case "completed":
                // Normalmente Windows sigue solo; si quedó en pausa, se le pide continuar.
                if let estado = sesion.ejecutar(["execute": "query-status"]) as? [String: Any],
                   (estado["running"] as? Bool) != true {
                    _ = sesion.ejecutar(["execute": "cont"])
                }
                return nil
            case "failed":
                return info["error-desc"] as? String ?? "carga fallida"
            default:
                continue
            }
        }
        return "tardó demasiado"
    }

    /// Una conversación con QEMU por QMP: cada comando con su respuesta (la parte «return»).
    final class Sesion {
        private let descriptor: Int32
        private var pendiente = Data()
        /// Lo que dijo QEMU en el último error (o por qué se cortó).
        private(set) var error = "QEMU no contestó"

        private init(descriptor: Int32) {
            self.descriptor = descriptor
        }

        deinit {
            close(descriptor)
        }

        /// Se conecta (reintentando cada cuarto de segundo), lee el saludo y pide el modo de comandos.
        static func abrir(_ ruta: String, intentos: Int) -> Sesion? {
            for intento in 0..<max(1, intentos) {
                if intento > 0 { usleep(250_000) }
                guard let descriptor = QMP.conectar(ruta) else { continue }
                let sesion = Sesion(descriptor: descriptor)
                guard sesion.linea(espera: 10) != nil,
                      sesion.ejecutar(["execute": "qmp_capabilities"]) != nil else { continue }
                return sesion
            }
            return nil
        }

        /// La respuesta de QEMU, o nil si contestó con un error, se cortó o no contestó en `espera` segundos.
        func ejecutar(_ comando: [String: Any], espera: TimeInterval = 15) -> Any? {
            guard var datos = try? JSONSerialization.data(withJSONObject: comando) else { return nil }
            datos.append(0x0A)
            let escritos = datos.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
            guard escritos == datos.count else {
                error = "no pude escribirle a QEMU"
                return nil
            }
            let limite = Date().addingTimeInterval(espera)
            while let texto = linea(espera: max(0, limite.timeIntervalSinceNow)) {
                guard let objeto = (try? JSONSerialization.jsonObject(with: Data(texto.utf8))) as? [String: Any] else { continue }
                if let respuesta = objeto["return"] {
                    return respuesta
                }
                if let falla = objeto["error"] as? [String: Any] {
                    error = falla["desc"] as? String ?? "error de QEMU"
                    return nil
                }
                // Un evento («event»): se salta.
            }
            return nil
        }

        /// La siguiente línea; nil si QEMU cerró el socket o si se acabó la espera.
        private func linea(espera: TimeInterval) -> String? {
            let limite = Date().addingTimeInterval(espera)
            while true {
                if let salto = pendiente.firstIndex(of: 0x0A) {
                    let texto = pendiente[pendiente.startIndex..<salto]
                    pendiente.removeSubrange(pendiente.startIndex...salto)
                    return String(decoding: texto, as: UTF8.self)
                }
                var buffer = [UInt8](repeating: 0, count: 4096)
                let capacidad = buffer.count
                let leidos = read(descriptor, &buffer, capacidad)
                if leidos > 0 {
                    pendiente.append(contentsOf: buffer[0..<leidos])
                    continue
                }
                if leidos == 0 {
                    error = "QEMU se cerró"
                    return nil
                }
                // Sin datos todavía (la espera del socket es de 5 segundos): se sigue esperando hasta el límite.
                if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) && Date() < limite {
                    continue
                }
                error = "QEMU no contestó a tiempo"
                return nil
            }
        }
    }

    private struct LectorLineas {
        let descriptor: Int32
        var pendiente = Data()

        init(descriptor: Int32) {
            self.descriptor = descriptor
        }

        mutating func siguiente() -> String? {
            while true {
                if let salto = pendiente.firstIndex(of: 0x0A) {
                    let linea = pendiente[pendiente.startIndex..<salto]
                    pendiente.removeSubrange(pendiente.startIndex...salto)
                    return String(decoding: linea, as: UTF8.self)
                }
                var buffer = [UInt8](repeating: 0, count: 4096)
                let capacidad = buffer.count
                let leidos = read(descriptor, &buffer, capacidad)
                guard leidos > 0 else { return nil }
                pendiente.append(contentsOf: buffer[0..<leidos])
            }
        }
    }
}

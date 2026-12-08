import Foundation
import Virtualization

/// Cómo está la memoria del Mac según macOS.
enum PresionMemoria {
    case normal, aviso, critica
}

/// Controla una cápsula: arma la máquina virtual, la lanza, la pausa, la suspende
/// y maneja el globo de memoria que le devuelve RAM al Mac.
final class ControladorCapsula: NSObject, ObservableObject, VZVirtualMachineDelegate {
    static let etiquetaCompartida = "compartida"

    @Published var config: ConfigCapsula
    @Published private(set) var estado: VZVirtualMachine.State = .stopped
    @Published private(set) var maquina: VZVirtualMachine?
    @Published private(set) var objetivoMB: Int
    @Published var modoAutomatico = true {
        didSet {
            if modoAutomatico { aplicarModoAutomatico() }
        }
    }
    @Published private(set) var presion: PresionMemoria = .normal
    @Published private(set) var inicioMision: Date?
    @Published private(set) var momentoLanzamiento: Date?
    @Published private(set) var admiteSuspender = false
    @Published var aviso: String?
    /// La cápsula vive en un disco que ahora no está conectado.
    @Published var desconectada = false
    /// La cápsula en órbita tiene conectada la esclusa de carga.
    @Published private(set) var esclusaConectada = false

    /// La esclusa de carga de esta cápsula: la carpeta que comparten la Mac y Linux para pasarse archivos.
    private(set) lazy var esclusa: Esclusa = {
        let esclusa = Esclusa(idCapsula: self.config.id)
        esclusa.carpetaPropia = { [weak self] in self?.carpetaEsclusaWindows }
        return esclusa
    }()

    /// Windows solo ve la Mac por la red (SMB): su esclusa es la carpeta Esclusa de la carpeta compartida
    /// (en Windows, Z:\Esclusa). Sin carpeta compartida, Windows no tiene esclusa.
    var carpetaEsclusaWindows: URL? {
        guard config.esWindows, let ruta = config.rutaCompartida, !ruta.isEmpty else { return nil }
        return URL(fileURLWithPath: ruta, isDirectory: true).appendingPathComponent("Esclusa", isDirectory: true)
    }

    /// La biblioteca se entera cuando la cápsula se enciende o se apaga.
    var alCambiarActividad: ((UUID, Bool) -> Void)?

    private var observacion: NSKeyValueObservation?
    private var fuentePresion: DispatchSourceMemoryPressure?
    /// El candado del disco mientras esta cápsula corre con el motor de Apple (ver CandadoDisco).
    private var candadoDisco: Int32 = -1

    init(config: ConfigCapsula) {
        self.config = config
        self.objetivoMB = config.memoriaMB
        super.init()
    }

    deinit {
        fuentePresion?.cancel()
        observacion?.invalidate()
        CandadoDisco.soltar(candadoDisco)
    }

    // MARK: - Estado

    var estaActiva: Bool {
        switch estado {
        case .stopped, .error:
            return false
        default:
            return true
        }
    }

    var tieneEstadoGuardado: Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: Rutas.estado(config.id).path) || fm.fileExists(atPath: Rutas.estadoQEMU(config.id).path)
    }

    /// La cápsula corre con el motor GPU: lanzada desde esta app o, si la app se cerró y se volvió a abrir
    /// mientras tanto, porque otro proceso tiene el candado de su disco.
    var enMotorGPU: Bool {
        if MotorGPU.compartido.activa(config.id) { return true }
        guard !estaActiva, candadoDisco < 0, !desconectada else { return false }
        return CandadoDisco.ocupadoPorOtro(config.id)
    }

    /// Corre en la ventana de QEMU (las cápsulas de Windows).
    var enQEMU: Bool { MotorQEMU.compartido.activa(config.id) }

    /// Encendida con cualquier motor: mientras tanto no se cambian sus ajustes ni su disco.
    var ocupada: Bool { estaActiva || enQEMU || (!config.esWindows && enMotorGPU) }

    /// La válvula nunca deja a la cápsula con menos de 1 GB ni con menos de una cuarta parte de su RAM.
    var minimoMB: Int {
        max(1024, (config.memoriaMB / 4) / 256 * 256)
    }

    // MARK: - Configuración de la máquina virtual

    static func construirConfiguracion(_ c: ConfigCapsula, conEsclusa: Bool) throws -> VZVirtualMachineConfiguration {
        let ajustes = Ajustes.compartidos
        let configuracion = VZVirtualMachineConfiguration()

        configuracion.cpuCount = min(
            max(c.cpus, VZVirtualMachineConfiguration.minimumAllowedCPUCount),
            VZVirtualMachineConfiguration.maximumAllowedCPUCount
        )
        let memoriaPedida = UInt64(c.memoriaMB) * 1_048_576
        configuracion.memorySize = min(
            max(memoriaPedida, VZVirtualMachineConfiguration.minimumAllowedMemorySize),
            VZVirtualMachineConfiguration.maximumAllowedMemorySize
        )

        let plataforma = VZGenericPlatformConfiguration()
        if let identificador = VZGenericMachineIdentifier(dataRepresentation: c.identificadorMaquina) {
            plataforma.machineIdentifier = identificador
        }
        configuracion.platform = plataforma

        let arranque = VZEFIBootLoader()
        let rutaNVRAM = Rutas.nvram(c.id)
        if FileManager.default.fileExists(atPath: rutaNVRAM.path) {
            arranque.variableStore = VZEFIVariableStore(url: rutaNVRAM)
        } else {
            arranque.variableStore = try VZEFIVariableStore(creatingVariableStoreAt: rutaNVRAM)
        }
        configuracion.bootLoader = arranque

        var almacenamiento: [VZStorageDeviceConfiguration] = []
        if let iso = c.rutaISO, !iso.isEmpty {
            guard FileManager.default.fileExists(atPath: iso) else {
                throw ErrorCapsula.mensaje(ajustes.t(
                    "No encuentro la ISO en \(iso). Elige otra o quítala en la lista de prevuelo.",
                    "Can't find the ISO at \(iso). Pick another one or remove it in the pre-flight checklist."))
            }
            let adjuntoISO = try VZDiskImageStorageDeviceAttachment(url: URL(fileURLWithPath: iso), readOnly: true)
            almacenamiento.append(VZUSBMassStorageDeviceConfiguration(attachment: adjuntoISO))
        }
        let adjuntoDisco = try VZDiskImageStorageDeviceAttachment(
            url: Rutas.disco(c.id),
            readOnly: false,
            cachingMode: .cached,
            synchronizationMode: .full
        )
        almacenamiento.append(VZVirtioBlockDeviceConfiguration(attachment: adjuntoDisco))
        configuracion.storageDevices = almacenamiento

        let red = VZVirtioNetworkDeviceConfiguration()
        red.attachment = VZNATNetworkDeviceAttachment()
        if let mac = VZMACAddress(string: c.direccionMAC) {
            red.macAddress = mac
        }
        configuracion.networkDevices = [red]

        let grafica = VZVirtioGraphicsDeviceConfiguration()
        grafica.scanouts = [
            VZVirtioGraphicsScanoutConfiguration(widthInPixels: c.anchoPantalla, heightInPixels: c.altoPantalla)
        ]
        configuracion.graphicsDevices = [grafica]

        configuracion.keyboards = [VZUSBKeyboardConfiguration()]
        configuracion.pointingDevices = [VZUSBScreenCoordinatePointingDeviceConfiguration()]
        configuracion.entropyDevices = [VZVirtioEntropyDeviceConfiguration()]
        configuracion.memoryBalloonDevices = [VZVirtioTraditionalMemoryBalloonDeviceConfiguration()]

        if c.audio {
            let sonido = VZVirtioSoundDeviceConfiguration()
            let salida = VZVirtioSoundDeviceOutputStreamConfiguration()
            salida.sink = VZHostAudioOutputStreamSink()
            sonido.streams = [salida]
            configuracion.audioDevices = [sonido]
        }

        if c.portapapeles {
            let consola = VZVirtioConsoleDeviceConfiguration()
            let puerto = VZVirtioConsolePortConfiguration()
            puerto.name = VZSpiceAgentPortAttachment.spiceAgentPortName
            let agente = VZSpiceAgentPortAttachment()
            agente.sharesClipboard = true
            puerto.attachment = agente
            consola.ports[0] = puerto
            configuracion.consoleDevices = [consola]
        }

        var compartidos: [VZDirectorySharingDeviceConfiguration] = []
        if let ruta = c.rutaCompartida, !ruta.isEmpty {
            var esCarpeta: ObjCBool = false
            if FileManager.default.fileExists(atPath: ruta, isDirectory: &esCarpeta), esCarpeta.boolValue {
                let carpeta = VZSharedDirectory(url: URL(fileURLWithPath: ruta, isDirectory: true), readOnly: c.compartidaSoloLectura)
                let dispositivo = VZVirtioFileSystemDeviceConfiguration(tag: etiquetaCompartida)
                dispositivo.share = VZSingleDirectoryShare(directory: carpeta)
                compartidos.append(dispositivo)
            }
        }
        // La esclusa de carga: otra carpeta compartida, propia de la cápsula, para arrastrar archivos.
        if conEsclusa, let carpeta = Esclusa.preparar(c.id) {
            let dispositivo = VZVirtioFileSystemDeviceConfiguration(tag: Esclusa.etiqueta)
            dispositivo.share = VZSingleDirectoryShare(directory: VZSharedDirectory(url: carpeta, readOnly: false))
            compartidos.append(dispositivo)
        }
        configuracion.directorySharingDevices = compartidos

        try configuracion.validate()
        return configuracion
    }

    // MARK: - Lanzar

    /// Arranca la cápsula con su motor: Windows con QEMU; Linux con el de Apple o, si la cápsula lo pide y esta Mac lo
    /// tiene, con el motor GPU. `conMotorDeApple` fuerza el de Apple esta vez (el botón «Motor normal»).
    func lanzar(conservarAviso: Bool = false, conMotorDeApple: Bool = false) {
        guard !estaActiva else { return }
        // Windows no corre con el motor de Apple: sus cápsulas van con QEMU, en su propia ventana.
        if config.esWindows {
            MotorQEMU.compartido.lanzar(self)
            return
        }
        // Una misión suspendida solo continúa con el motor de Apple, y un reintento interno se queda en él.
        if config.prefiereMotorGPU && !conMotorDeApple && !conservarAviso && MotorGPU.disponible && !tieneEstadoGuardado {
            MotorGPU.compartido.lanzar(self)
            return
        }
        if !conservarAviso { aviso = nil }
        if desconectada {
            aviso = Ajustes.compartidos.t("Conecta el disco de esta cápsula para lanzarla.", "Connect this capsule's disk to launch it.")
            return
        }
        if MotorGPU.compartido.activa(config.id) {
            aviso = Ajustes.compartidos.t("Esta cápsula está encendida con el motor GPU, en su propia ventana.",
                                          "This capsule is running on the GPU engine, in its own window.")
            return
        }
        // Mientras el motor de Apple use el disco, el motor GPU no puede abrirlo (ni al revés).
        if candadoDisco < 0 {
            switch CandadoDisco.tomar(config.id) {
            case .tomado(let descriptor):
                candadoDisco = descriptor
            case .ocupado:
                aviso = Ajustes.compartidos.t(
                    "Otra ventana (el motor GPU) está usando el disco de esta cápsula. Apágala antes de lanzarla aquí.",
                    "Another window (the GPU engine) is using this capsule's disk. Shut it down before launching it here.")
                return
            case .sinArchivo:
                break
            }
        }

        let configuracion: VZVirtualMachineConfiguration
        do {
            configuracion = try ControladorCapsula.construirConfiguracion(config, conEsclusa: tocaConectarEsclusa())
        } catch {
            soltarCandado()
            aviso = error.localizedDescription
            return
        }
        esclusaConectada = configuracion.directorySharingDevices.contains { dispositivo in
            (dispositivo as? VZVirtioFileSystemDeviceConfiguration)?.tag == Esclusa.etiqueta
        }
        #if arch(arm64)
        admiteSuspender = (try? configuracion.validateSaveRestoreSupport()) != nil
        #else
        admiteSuspender = false
        #endif

        let vm = VZVirtualMachine(configuration: configuracion)
        vm.delegate = self
        observacion?.invalidate()
        observacion = vm.observe(\.state, options: [.new]) { [weak self] observada, _ in
            let nuevo = observada.state
            DispatchQueue.main.async {
                self?.actualizarEstado(nuevo)
            }
        }
        maquina = vm
        objetivoMB = config.memoriaMB
        momentoLanzamiento = Date()
        Sonidos.reproducir(.quindarInicio)

        #if arch(arm64)
        let archivoEstado = Rutas.estado(config.id)
        if FileManager.default.fileExists(atPath: archivoEstado.path) {
            vm.restoreMachineStateFrom(url: archivoEstado) { [weak self] falla in
                guard let self = self else { return }
                if let falla = falla {
                    // El estado guardado ya no sirve: se borra y se lanza una máquina nueva desde cero.
                    try? FileManager.default.removeItem(at: archivoEstado)
                    self.aviso = Ajustes.compartidos.t(
                        "No pude continuar donde se quedó (\(falla.localizedDescription)). Arranqué desde cero.",
                        "Couldn't resume where it left off (\(falla.localizedDescription)). Started fresh.")
                    DispatchQueue.main.async { [weak self] in
                        self?.lanzar(conservarAviso: true)
                    }
                    return
                }
                vm.resume { [weak self] resultado in
                    try? FileManager.default.removeItem(at: archivoEstado)
                    if case .failure(let falla) = resultado {
                        self?.aviso = falla.localizedDescription
                    }
                }
            }
            return
        }
        #else
        // En Mac con Intel no se puede restaurar una memoria guardada. Si llegó una (por ejemplo, al migrar
        // desde una Mac con Apple Silicon), se borra: el disco va a cambiar y ese estado ya no le correspondería.
        let archivoEstado = Rutas.estado(config.id)
        if FileManager.default.fileExists(atPath: archivoEstado.path) {
            try? FileManager.default.removeItem(at: archivoEstado)
            aviso = Ajustes.compartidos.t(
                "Esta cápsula se suspendió en una Mac con Apple Silicon y en esta Mac no puede continuar donde se quedó. Arrancó desde cero.",
                "This capsule was suspended on an Apple silicon Mac and can't resume on this Mac. It started fresh.")
        }
        #endif
        arrancar(vm)
    }

    /// La esclusa se conecta si la cápsula la tiene encendida. Una misión suspendida continúa con el mismo
    /// equipo con el que se guardó: si entonces no había esclusa, tampoco se conecta ahora.
    private func tocaConectarEsclusa() -> Bool {
        #if arch(arm64)
        if FileManager.default.fileExists(atPath: Rutas.estado(config.id).path) {
            return FileManager.default.fileExists(atPath: Rutas.estadoConEsclusa(config.id).path)
        }
        #endif
        return config.usaEsclusa
    }

    /// Apple solo permite guardar y restaurar el estado de una máquina virtual en Mac con Apple Silicon.
    static var suspenderDisponible: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }

    private func arrancar(_ vm: VZVirtualMachine) {
        vm.start { [weak self] resultado in
            if case .failure(let falla) = resultado {
                self?.aviso = Ajustes.compartidos.t("No pude lanzar la cápsula: ", "Couldn't launch the capsule: ")
                    + falla.localizedDescription
            }
        }
    }

    private func actualizarEstado(_ nuevo: VZVirtualMachine.State) {
        let estabaActiva = estaActiva
        estado = nuevo
        switch nuevo {
        case .running:
            if inicioMision == nil { inicioMision = Date() }
            vigilarPresion()
            aplicarModoAutomatico()
        case .stopped, .error:
            dejarDeVigilarPresion()
            soltarCandado()
            inicioMision = nil
            objetivoMB = config.memoriaMB
            if estabaActiva {
                observacion?.invalidate()
                observacion = nil
                maquina = nil
                esclusaConectada = false
                Sonidos.reproducir(.quindarFin)
            }
        default:
            break
        }
        if estabaActiva != estaActiva {
            alCambiarActividad?(config.id, estaActiva)
        }
    }

    private func soltarCandado() {
        CandadoDisco.soltar(candadoDisco)
        candadoDisco = -1
    }

    // MARK: - Mandos

    func pausar() {
        maquina?.pause { [weak self] resultado in
            if case .failure(let falla) = resultado { self?.aviso = falla.localizedDescription }
        }
    }

    func reanudar() {
        maquina?.resume { [weak self] resultado in
            if case .failure(let falla) = resultado { self?.aviso = falla.localizedDescription }
        }
    }

    /// Como el botón de encendido de una PC: Linux se apaga ordenadamente.
    func pedirApagado() {
        guard let vm = maquina else { return }
        guard vm.canRequestStop else {
            aviso = Ajustes.compartidos.t(
                "El sistema de la cápsula no aceptó la orden de apagado. Apágalo desde dentro o usa ABORTAR.",
                "The capsule's system didn't accept the shutdown request. Shut it down from inside or use ABORT.")
            return
        }
        do {
            try vm.requestStop()
        } catch {
            aviso = error.localizedDescription
        }
    }

    /// Corta la corriente. Solo para cuando el sistema de la cápsula ya no responde.
    func abortar() {
        maquina?.stop { [weak self] falla in
            if let falla = falla { self?.aviso = falla.localizedDescription }
        }
    }

    /// Guarda toda la memoria de la cápsula en disco y la apaga. Al lanzarla, continúa donde estaba.
    func suspender() {
        #if arch(arm64)
        guard let vm = maquina, admiteSuspender else { return }
        let archivo = Rutas.estado(config.id)
        // Se anota si este estado lleva esclusa, para armar el mismo equipo al continuar.
        let marcaEsclusa = Rutas.estadoConEsclusa(config.id)
        if esclusaConectada {
            _ = FileManager.default.createFile(atPath: marcaEsclusa.path, contents: nil)
        } else {
            try? FileManager.default.removeItem(at: marcaEsclusa)
        }
        let guardar: () -> Void = { [weak self] in
            vm.saveMachineStateTo(url: archivo) { falla in
                if let falla = falla {
                    self?.aviso = Ajustes.compartidos.t("No pude guardar el estado: ", "Couldn't save the state: ")
                        + falla.localizedDescription
                    try? FileManager.default.removeItem(at: archivo)
                    vm.resume { _ in }
                    return
                }
                vm.stop { _ in }
            }
        }
        if vm.state == .paused {
            guardar()
        } else {
            vm.pause { [weak self] resultado in
                if case .failure(let falla) = resultado {
                    self?.aviso = falla.localizedDescription
                    return
                }
                guardar()
            }
        }
        #endif
    }

    // MARK: - Globo de memoria

    func fijarObjetivo(_ mb: Int) {
        let limitado = min(config.memoriaMB, max(minimoMB, mb))
        objetivoMB = limitado
        guard let globo = maquina?.memoryBalloonDevices.first as? VZVirtioTraditionalMemoryBalloonDevice else { return }
        globo.targetVirtualMachineMemorySize = UInt64(limitado) * 1_048_576
    }

    private func aplicarModoAutomatico() {
        guard modoAutomatico, estado == .running else { return }
        switch presion {
        case .normal:
            fijarObjetivo(config.memoriaMB)
        case .aviso:
            fijarObjetivo(config.memoriaMB * 3 / 4)
        case .critica:
            fijarObjetivo(config.memoriaMB / 2)
        }
    }

    private func vigilarPresion() {
        guard fuentePresion == nil else { return }
        let fuente = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        fuente.setEventHandler { [weak self] in
            guard let self = self, let evento = self.fuentePresion?.data else { return }
            if evento.contains(.critical) {
                self.presion = .critica
            } else if evento.contains(.warning) {
                self.presion = .aviso
            } else {
                self.presion = .normal
            }
            self.aplicarModoAutomatico()
        }
        fuentePresion = fuente
        fuente.resume()
    }

    private func dejarDeVigilarPresion() {
        fuentePresion?.cancel()
        fuentePresion = nil
        presion = .normal
    }

    // MARK: - VZVirtualMachineDelegate

    func guestDidStop(_ virtualMachine: VZVirtualMachine) {
        // El estado se actualiza por observación; aquí no hace falta nada más.
    }

    func virtualMachine(_ virtualMachine: VZVirtualMachine, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            self?.aviso = Ajustes.compartidos.t("La cápsula se detuvo por una falla: ", "The capsule stopped because of a fault: ")
                + error.localizedDescription
        }
    }
}

extension ControladorCapsula {
    func textoEstado(_ a: Ajustes) -> String {
        switch estado {
        case .stopped:
            if desconectada { return a.t("Disco desconectado", "Disk disconnected") }
            if MotorGPU.compartido.activa(config.id) { return a.t("En órbita · motor GPU", "In orbit · GPU engine") }
            if MotorQEMU.compartido.activa(config.id) { return a.t("En órbita · QEMU", "In orbit · QEMU") }
            return tieneEstadoGuardado ? a.t("Suspendida", "Suspended") : a.t("En tierra", "On the pad")
        case .starting:
            return a.t("Cuenta regresiva", "Countdown")
        case .running:
            return a.t("En órbita", "In orbit")
        case .paused:
            return a.t("En pausa", "On hold")
        case .pausing:
            return a.t("Pausando…", "Holding…")
        case .resuming:
            return a.t("Reanudando…", "Resuming…")
        case .stopping:
            return a.t("Reingresando…", "Re-entering…")
        case .saving:
            return a.t("Guardando estado…", "Saving state…")
        case .restoring:
            return a.t("Restaurando estado…", "Restoring state…")
        case .error:
            return a.t("Falla", "Fault")
        @unknown default:
            return "—"
        }
    }
}

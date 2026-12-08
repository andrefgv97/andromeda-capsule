import Foundation
import Virtualization

/// El sistema de una cápsula. Linux corre con el motor de Apple; Windows 11, con QEMU (por ahora, en Mac con Intel).
enum Sistema: String, Codable, CaseIterable {
    case linux, windows

    var nombre: String { self == .windows ? "Windows 11" : "Linux" }
}

/// El motor con que «Lanzar» arranca una cápsula de Linux: el de Apple (Virtualization.framework, en esta ventana)
/// o el motor GPU (libkrun, en su propia ventana; solo en Mac con Apple Silicon).
enum MotorCapsula: String, Codable, CaseIterable {
    case apple, gpu
}

/// Cómo ve Windows su disco con QEMU. NVMe es el de siempre; SATA (AHCI) permite suspender, porque QEMU no sabe
/// guardar el estado de un disco NVMe. Se elige al crear la cápsula: Windows no arranca si después cambia.
enum InterfazDisco: String, Codable {
    case nvme, sata
}

/// Todo lo que define a una cápsula (una máquina virtual Linux). Se guarda como config.json dentro de su paquete.
struct ConfigCapsula: Codable, Identifiable, Hashable {
    var id: UUID
    var nombre: String
    var cpus: Int
    var memoriaMB: Int
    var discoGB: Int
    var rutaISO: String?
    var rutaCompartida: String?
    var compartidaSoloLectura: Bool
    var anchoPantalla: Int
    var altoPantalla: Int
    var audio: Bool
    var portapapeles: Bool
    var atajosDelSistema: Bool
    var direccionMAC: String
    var identificadorMaquina: Data
    var creada: Date
    /// La esclusa de carga (arrastrar archivos entre la Mac y Linux). Si falta, cuenta como conectada.
    var esclusa: Bool?
    /// La resolución de Linux sigue el tamaño de la ventana (o de la pantalla completa). Si falta, cuenta como sí.
    /// Apagada, Linux se queda con la resolución elegida y la app la amplía para llenar el espacio.
    var pantallaAdaptable: Bool?
    /// Linux o Windows. Si falta (cápsulas de antes de la 1.6), es Linux.
    var sistema: Sistema?
    /// Con qué motor arranca «Lanzar» (cápsulas de Linux). Si falta, el de Apple.
    var motor: MotorCapsula?
    /// Windows: si se conecta el disco de controladores virtio-win como un segundo CD. Si falta, sí.
    var discoControladores: Bool?
    /// Windows: el disco por NVMe o por SATA (el que permite suspender). Si falta (cápsulas de antes de la 1.9), NVMe.
    var interfazDisco: InterfazDisco?
    /// Windows: para qué procesador es («x86_64» en Mac con Intel, «arm64» en Apple Silicon). Si falta, x86_64.
    var arquitectura: String?

    var usaEsclusa: Bool { esclusa ?? true }
    var adaptaPantalla: Bool { pantallaAdaptable ?? true }
    var sistemaReal: Sistema { sistema ?? .linux }
    var esWindows: Bool { sistemaReal == .windows }
    var motorReal: MotorCapsula { esWindows ? .apple : (motor ?? .apple) }
    /// Si «Lanzar» usa el motor GPU (cuando esta Mac lo tiene).
    var prefiereMotorGPU: Bool { motorReal == .gpu }
    var usaDiscoControladores: Bool { discoControladores ?? true }
    var interfazDiscoReal: InterfazDisco { interfazDisco ?? .nvme }
    var arquitecturaWindows: String { arquitectura ?? "x86_64" }
    /// Windows 11 para ARM (Mac con Apple Silicon).
    var esWindowsARM: Bool { esWindows && arquitecturaWindows == "arm64" }
    /// Windows se puede suspender (QEMU guarda su memoria) si la cápsula se creó con disco SATA (solo en Intel).
    var puedeSuspenderWindows: Bool { esWindows && !esWindowsARM && interfazDiscoReal == .sata }

    /// Una cápsula nueva con valores razonables para el Mac donde corre la app.
    static func borrador() -> ConfigCapsula {
        let sugeridaMB = max(2048, min(8192, (Limites.memoriaFisicaMB / 4) / 1024 * 1024))
        return ConfigCapsula(
            id: UUID(),
            nombre: "",
            cpus: max(2, min(4, Limites.nucleos / 2)),
            memoriaMB: sugeridaMB,
            discoGB: 64,
            rutaISO: nil,
            rutaCompartida: nil,
            compartidaSoloLectura: false,
            anchoPantalla: 1920,
            altoPantalla: 1200,
            audio: true,
            portapapeles: true,
            atajosDelSistema: false,
            direccionMAC: VZMACAddress.randomLocallyAdministered().string,
            identificadorMaquina: VZGenericMachineIdentifier().dataRepresentation,
            creada: Date()
        )
    }

    var resumen: String {
        "\(sistemaReal.nombre) · \(cpus) CPU · \(Formato.memoria(memoriaMB)) RAM · \(discoGB) GB"
    }

    /// Lo que pide Windows 11: al menos 4 GB de RAM y 64 GB de disco, y dos procesadores.
    static let memoriaMinimaWindowsMB = 4096
    static let discoMinimoWindowsGB = 64

    /// Pasa el borrador a Windows (o de vuelta a Linux) con valores que le sirvan.
    mutating func cambiarSistema(_ nuevo: Sistema) {
        sistema = nuevo
        if nuevo == .windows {
            cpus = max(2, min(4, Limites.nucleosFisicos))
            memoriaMB = max(ConfigCapsula.memoriaMinimaWindowsMB,
                            min(8192, (Limites.memoriaFisicaMB / 2) / 1024 * 1024))
            discoGB = max(discoGB, 128)
            anchoPantalla = 1920
            altoPantalla = 1080
            rutaCompartida = nil
            portapapeles = true
            esclusa = false
            // Windows para el procesador de esta Mac. En Intel se puede suspender (disco SATA; el formulario deja
            // elegir NVMe); en Apple Silicon (Windows para ARM) el disco va por NVMe.
            arquitectura = Limites.arquitectura
            interfazDisco = arquitectura == "arm64" ? nil : .sata
        } else {
            esclusa = nil
            portapapeles = true
            interfazDisco = nil
            arquitectura = nil
        }
    }

    /// Indica si dos configuraciones describen el mismo hardware virtual.
    /// Si el hardware cambia, un estado suspendido ya no se puede restaurar.
    func mismoHardware(que otra: ConfigCapsula) -> Bool {
        cpus == otra.cpus
            && memoriaMB == otra.memoriaMB
            && rutaISO == otra.rutaISO
            && rutaCompartida == otra.rutaCompartida
            && compartidaSoloLectura == otra.compartidaSoloLectura
            && anchoPantalla == otra.anchoPantalla
            && altoPantalla == otra.altoPantalla
            && audio == otra.audio
            && portapapeles == otra.portapapeles
            && usaEsclusa == otra.usaEsclusa
            && usaDiscoControladores == otra.usaDiscoControladores
            && interfazDiscoReal == otra.interfazDiscoReal
    }
}

/// Copia del disco y de la NVRAM de una cápsula apagada, a la que se puede volver.
struct Instantanea: Codable, Identifiable, Hashable {
    var id: UUID
    var nombre: String
    var fecha: Date
}

enum ErrorCapsula: LocalizedError {
    case mensaje(String)

    var errorDescription: String? {
        switch self {
        case .mensaje(let texto):
            return texto
        }
    }
}

/// Dónde vive cada cápsula. Las de la app: ~/Library/Application Support/Andromeda Capsule/Capsulas/<id>.capsula.
/// Las que guardas en otro disco viven en la carpeta que elijas, y la app guarda un enlace <id>.enlace en su carpeta.
enum Rutas {
    static let raiz: URL = {
        let soporte = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return soporte
            .appendingPathComponent("Andromeda Capsule", isDirectory: true)
            .appendingPathComponent("Capsulas", isDirectory: true)
    }()

    private static let candado = NSLock()
    private static var externos: [UUID: URL] = [:]

    /// Fija (o quita, con nil) la ubicación de una cápsula guardada fuera de la carpeta de la app.
    static func fijarExterno(_ id: UUID, _ url: URL?) {
        candado.lock()
        defer { candado.unlock() }
        externos[id] = url
    }

    /// Dónde está una cápsula guardada fuera de la carpeta de la app; nil si vive en ella.
    static func externo(_ id: UUID) -> URL? {
        candado.lock()
        defer { candado.unlock() }
        return externos[id]
    }

    static func interno(_ id: UUID) -> URL {
        raiz.appendingPathComponent("\(id.uuidString).capsula", isDirectory: true)
    }

    static func enlace(_ id: UUID) -> URL {
        raiz.appendingPathComponent("\(id.uuidString).enlace")
    }

    static func paquete(_ id: UUID) -> URL {
        externo(id) ?? interno(id)
    }

    static func config(_ id: UUID) -> URL { paquete(id).appendingPathComponent("config.json") }
    static func disco(_ id: UUID) -> URL { paquete(id).appendingPathComponent("disco.img") }
    static func nvram(_ id: UUID) -> URL { paquete(id).appendingPathComponent("nvram.bin") }
    /// Las variables UEFI de una cápsula de Windows (QEMU).
    static func variablesUEFI(_ id: UUID) -> URL { paquete(id).appendingPathComponent("efi-vars.fd") }
    /// El estado del TPM 2.0 de una cápsula de Windows (swtpm).
    static func tpm(_ id: UUID) -> URL { paquete(id).appendingPathComponent("tpm", isDirectory: true) }
    /// Candado del disco: lo toma el motor que esté usando la cápsula (ver CandadoDisco).
    static func candado(_ id: UUID) -> URL { paquete(id).appendingPathComponent("motor.candado") }
    static func estado(_ id: UUID) -> URL { paquete(id).appendingPathComponent("estado.vzvmsave") }
    /// La memoria de Windows guardada por QEMU al suspender, y la versión del paquete QEMU que la guardó.
    static func estadoQEMU(_ id: UUID) -> URL { paquete(id).appendingPathComponent("estado-qemu.bin") }
    static func estadoQEMUInfo(_ id: UUID) -> URL { paquete(id).appendingPathComponent("estado-qemu.json") }
    /// Marca de que el estado guardado se tomó con la esclusa conectada: al continuar se arma el mismo equipo.
    static func estadoConEsclusa(_ id: UUID) -> URL { paquete(id).appendingPathComponent("estado.esclusa") }
    static func instantaneas(_ id: UUID) -> URL {
        paquete(id).appendingPathComponent("instantaneas", isDirectory: true)
    }
}

/// Qué tanto de la Mac deja a la vista de Linux una carpeta compartida demasiado amplia.
enum AlcanceCompartido {
    case disco, personal

    static func de(_ ruta: String?) -> AlcanceCompartido? {
        guard let ruta = ruta, !ruta.isEmpty else { return nil }
        let normal = URL(fileURLWithPath: ruta).standardizedFileURL.path
        if normal == "/" || normal == "/Volumes" || normal == "/System/Volumes/Data" {
            return .disco
        }
        let personal = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL.path
        if normal == personal || normal == "/Users" {
            return .personal
        }
        return nil
    }
}

/// Límites del Mac anfitrión y del framework de virtualización.
enum Limites {
    /// El procesador de esta Mac, como lo nombran las cápsulas de Windows.
    static var arquitectura: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    /// Procesadores que macOS reparte entre los programas. En un Mac Intel con Hyper-Threading son hilos:
    /// dos por cada núcleo.
    static var nucleos: Int { ProcessInfo.processInfo.processorCount }

    /// Núcleos de verdad. En Apple Silicon coinciden con `nucleos`; en un Mac Intel suelen ser la mitad.
    static let nucleosFisicos: Int = {
        var valor: Int32 = 0
        var tamano = MemoryLayout<Int32>.size
        if sysctlbyname("hw.physicalcpu", &valor, &tamano, nil, 0) == 0, valor > 0 {
            return Int(valor)
        }
        return ProcessInfo.processInfo.processorCount
    }()

    /// El disco virtual se elige en GB enteros dentro de este rango (Windows pide al menos 64).
    static let discoMinimoGB = 8
    static let discoMaximoGB = 4096

    static var memoriaFisicaMB: Int { Int(ProcessInfo.processInfo.physicalMemory / 1_048_576) }

    static var cpuMaximo: Int {
        max(1, min(VZVirtualMachineConfiguration.maximumAllowedCPUCount, nucleos))
    }

    /// Deja al menos 2 GB para macOS.
    static var memoriaMaximaMB: Int {
        let maximoVZ = Int(VZVirtualMachineConfiguration.maximumAllowedMemorySize / 1_048_576)
        return max(3072, min(maximoVZ, memoriaFisicaMB - 2048))
    }
}

enum Formato {
    static func memoria(_ mb: Int) -> String {
        if mb % 1024 == 0 {
            return "\(mb / 1024) GB"
        }
        return String(format: "%.1f GB", Double(mb) / 1024)
    }
}

enum CodificacionJSON {
    static let codificador: JSONEncoder = {
        let codificador = JSONEncoder()
        codificador.outputFormatting = [.prettyPrinted, .sortedKeys]
        codificador.dateEncodingStrategy = .iso8601
        return codificador
    }()

    static let decodificador: JSONDecoder = {
        let decodificador = JSONDecoder()
        decodificador.dateDecodingStrategy = .iso8601
        return decodificador
    }()
}

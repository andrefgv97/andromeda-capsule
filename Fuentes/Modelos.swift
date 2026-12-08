import Foundation
import Virtualization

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

    var usaEsclusa: Bool { esclusa ?? true }
    var adaptaPantalla: Bool { pantallaAdaptable ?? true }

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
        "Linux · \(cpus) CPU · \(Formato.memoria(memoriaMB)) RAM · \(discoGB) GB"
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
    /// Candado del disco: lo toma el motor que esté usando la cápsula (ver CandadoDisco).
    static func candado(_ id: UUID) -> URL { paquete(id).appendingPathComponent("motor.candado") }
    static func estado(_ id: UUID) -> URL { paquete(id).appendingPathComponent("estado.vzvmsave") }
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

    /// El disco virtual se elige en GB enteros dentro de este rango.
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

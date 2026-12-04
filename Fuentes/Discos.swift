import Foundation

/// Una cápsula guardada fuera de la carpeta de la app, por ejemplo en un disco externo.
/// La app guarda este enlace en su carpeta para encontrarla, con una copia de su configuración
/// para seguir mostrándola aunque el disco esté desconectado.
struct EnlaceCapsula: Codable {
    var ruta: String
    var marcador: Data?
    var config: ConfigCapsula
}

/// Lo que importa del disco donde vive (o viviría) una cápsula.
struct InfoVolumen {
    var nombre: String
    var libres: Int64?
    var interno: Bool
    var local: Bool
    var soloLectura: Bool
    var admiteDispersos: Bool
    var admiteClones: Bool
    var tamanoMaximoArchivo: Int64?

    init?(_ url: URL) {
        let claves: Set<URLResourceKey> = [
            .volumeLocalizedNameKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeIsInternalKey,
            .volumeIsLocalKey,
            .volumeIsReadOnlyKey,
            .volumeSupportsSparseFilesKey,
            .volumeSupportsFileCloningKey,
            .volumeMaximumFileSizeKey,
        ]
        guard let valores = try? url.resourceValues(forKeys: claves) else { return nil }
        nombre = valores.volumeLocalizedName ?? url.lastPathComponent
        if let importante = valores.volumeAvailableCapacityForImportantUsage, importante > 0 {
            libres = importante
        } else if let disponible = valores.volumeAvailableCapacity {
            libres = Int64(disponible)
        } else {
            libres = nil
        }
        interno = valores.volumeIsInternal ?? false
        local = valores.volumeIsLocal ?? true
        soloLectura = valores.volumeIsReadOnly ?? false
        admiteDispersos = valores.volumeSupportsSparseFiles ?? false
        admiteClones = valores.volumeSupportsFileCloning ?? false
        if let maximo = valores.volumeMaximumFileSize, maximo > 0 {
            tamanoMaximoArchivo = Int64(maximo)
        } else {
            tamanoMaximoArchivo = nil
        }
    }
}

/// Revisa, antes de crearla, si una cápsula cabe y funciona bien en la carpeta elegida.
/// Un error impide crearla; los avisos solo informan.
struct RevisionDestino {
    var error: String?
    var avisos: [String] = []
    var volumen: InfoVolumen?

    init(carpeta: URL, gb: Int, externo: Bool, a: Ajustes) {
        let bytes = Int64(gb) * 1_073_741_824
        volumen = InfoVolumen(carpeta)
        if externo {
            if carpeta.pathComponents.contains(where: { $0.hasSuffix(".capsula") }) {
                error = a.t("Esa carpeta es una cápsula. Elige el disco o una carpeta normal.",
                            "That folder is a capsule. Choose the disk or a regular folder.")
                return
            }
            if carpeta.standardizedFileURL.path.hasPrefix(Rutas.raiz.standardizedFileURL.path) {
                error = a.t("Esa es la carpeta interna de la app. Para guardarla ahí, elige «En esta Mac».",
                            "That's the app's own folder. To store it there, choose “On this Mac”.")
                return
            }
        }
        guard let v = volumen else {
            if externo {
                error = a.t("No puedo leer ese disco.", "Can't read that disk.")
            }
            return
        }
        if v.soloLectura || (externo && !FileManager.default.isWritableFile(atPath: carpeta.path)) {
            error = a.t("No puedo escribir en «\(v.nombre)». Si es un disco de Windows (NTFS), formatéalo como APFS con Utilidad de Discos.",
                        "Can't write to “\(v.nombre)”. If it's a Windows (NTFS) disk, format it as APFS with Disk Utility.")
            return
        }
        if let maximo = v.tamanoMaximoArchivo, maximo < bytes {
            let limite = Formato.bytes(maximo)
            error = a.t("«\(v.nombre)» no admite archivos de más de \(limite), como pasa con FAT32. Formatéalo como APFS con Utilidad de Discos.",
                        "“\(v.nombre)” can't hold files over \(limite), as happens with FAT32. Format it as APFS with Disk Utility.")
            return
        }
        if let libres = v.libres, libres < bytes {
            if v.admiteDispersos {
                avisos.append(a.t("Hay \(Formato.bytes(libres)) libres: alcanza para empezar, pero el disco virtual puede crecer hasta \(gb) GB.",
                                  "\(Formato.bytes(libres)) free: enough to start, but the virtual disk can grow up to \(gb) GB."))
            } else {
                error = a.t("No cabe: en «\(v.nombre)» el disco virtual ocupa sus \(gb) GB completos desde el principio y hay \(Formato.bytes(libres)) libres.",
                            "It doesn't fit: on “\(v.nombre)” the virtual disk takes its full \(gb) GB from the start, and there are \(Formato.bytes(libres)) free.")
                return
            }
        }
        if !v.admiteDispersos {
            avisos.append(a.t("«\(v.nombre)» no es APFS: el disco virtual ocupará sus \(gb) GB completos desde el principio. Para que crezca poco a poco, formatéalo como APFS.",
                              "“\(v.nombre)” isn't APFS: the virtual disk will take its full \(gb) GB from the start. To let it grow gradually, format it as APFS."))
        }
        if !v.admiteClones {
            avisos.append(a.t("Ahí, las instantáneas serán copias completas del disco virtual, no clones instantáneos.",
                              "There, snapshots will be full copies of the virtual disk, not instant clones."))
        }
        if !v.local {
            avisos.append(a.t("Es un disco en red: la cápsula irá más lenta y se detendrá si se corta la conexión.",
                              "It's a network disk: the capsule will be slower and will stop if the connection drops."))
        }
    }
}

/// Ayudantes para las cápsulas que viven en otros discos.
enum Discos {
    /// El nombre del disco donde está una ruta. Si el disco no está conectado, lo deduce de /Volumes/<nombre>.
    static func nombre(de url: URL) -> String {
        if let nombre = try? url.resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName {
            return nombre
        }
        let partes = url.standardizedFileURL.pathComponents
        if partes.count > 2, partes[1] == "Volumes" {
            return partes[2]
        }
        return url.deletingLastPathComponent().lastPathComponent
    }

    /// Un marcador de macOS: encuentra la carpeta aunque el disco cambie de nombre.
    static func marcador(de url: URL) -> Data? {
        try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Encuentra el paquete de una cápsula externa: primero con su marcador y luego con la última ruta conocida.
    /// Devuelve nil si su disco no está conectado.
    static func resolver(_ enlace: EnlaceCapsula) -> URL? {
        let fm = FileManager.default
        if let marcador = enlace.marcador {
            var obsoleto = false
            if let url = try? URL(resolvingBookmarkData: marcador,
                                  options: [.withoutUI, .withoutMounting],
                                  relativeTo: nil,
                                  bookmarkDataIsStale: &obsoleto),
               fm.fileExists(atPath: url.appendingPathComponent("config.json").path) {
                return url
            }
        }
        let url = URL(fileURLWithPath: enlace.ruta, isDirectory: true)
        return fm.fileExists(atPath: url.appendingPathComponent("config.json").path) ? url : nil
    }

    static func leerConfig(en paquete: URL) -> ConfigCapsula? {
        guard let datos = try? Data(contentsOf: paquete.appendingPathComponent("config.json")) else { return nil }
        return try? CodificacionJSON.decodificador.decode(ConfigCapsula.self, from: datos)
    }

    static func escribirEnlace(_ enlace: EnlaceCapsula) throws {
        let datos = try CodificacionJSON.codificador.encode(enlace)
        try datos.write(to: Rutas.enlace(enlace.config.id), options: .atomic)
    }

    /// Un nombre de archivo seguro a partir del nombre de la cápsula.
    static func nombreDeArchivo(_ nombre: String) -> String {
        var limpio = nombre
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while limpio.hasPrefix(".") {
            limpio.removeFirst()
        }
        return limpio.isEmpty ? "Capsula" : limpio
    }

    /// Un paquete que todavía no existe en esa carpeta: «Ubuntu.capsula», «Ubuntu 2.capsula»…
    static func paqueteLibre(para nombre: String, en carpeta: URL) -> URL {
        let base = nombreDeArchivo(nombre)
        var candidato = carpeta.appendingPathComponent("\(base).capsula", isDirectory: true)
        var numero = 2
        while FileManager.default.fileExists(atPath: candidato.path) {
            candidato = carpeta.appendingPathComponent("\(base) \(numero).capsula", isDirectory: true)
            numero += 1
        }
        return candidato
    }
}

extension Formato {
    /// Bytes como los muestra el Finder, por ejemplo «123.4 GB».
    static func bytes(_ valor: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: valor, countStyle: .file)
    }
}

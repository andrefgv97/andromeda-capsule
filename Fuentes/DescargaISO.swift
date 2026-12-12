import CryptoKit
import Darwin
import Foundation

/// La parte de la descarga que trabaja con archivos, sin red ni interfaz. La app la usa solo en su cola de descarga.
struct DescargaISO {
    struct Parte: Codable, Equatable {
        let archivo: String
        let tamano: Int64
        let sha256: String
    }

    struct Manifiesto: Codable, Equatable {
        let nombre: String
        let version: String
        let arquitectura: String
        let archivo: String
        let tamano: Int64
        let sha256: String
        let partes: [Parte]

        /// Validar sin sumar tamaños no comprobados, incluida la reserva para el archivo temporal.
        var tamanosValidos: Bool {
            var restante = tamano
            for parte in partes {
                guard parte.tamano > 0, parte.tamano <= restante else { return false }
                restante -= parte.tamano
            }
            guard restante == 0, let mayor = partes.map(\.tamano).max() else { return false }
            return tamano <= Int64.max - DescargaISO.holgura - mayor
        }
    }

    enum Fallo: Error {
        case sinEspacio(necesarios: Int64, libres: Int64)
        case desordenada
        case parteDanada(Int)
    }

    private static let holgura: Int64 = 512 * 1024 * 1024
    private let parcial: URL
    private let manifiesto: Manifiesto
    private var huella = SHA256()
    private(set) var partesUnidas = 0
    private(set) var bytes: Int64 = 0
    var sha256: String { Self.hexadecimal(huella.finalize()) }

    private static func hexadecimal(_ huella: SHA256.Digest) -> String {
        huella.map { String(format: "%02x", $0) }.joined()
    }

    /// Revisa una sola vez el prefijo contiguo. La parte incompleta y todo lo que siga a la primera
    /// huella incorrecta se descartan. Los errores de disco se propagan sin reiniciar la descarga.
    static func retomar(_ parcial: URL, _ m: Manifiesto, espacioLibre: () -> Int64?) throws -> DescargaISO {
        var descarga = DescargaISO(parcial: parcial, manifiesto: m)
        try descarga.revisarParcial()

        // Consultar el volumen después de recortar. Si ya está la ISO entera, solo falta comprobarla y renombrarla.
        let pendientes = m.partes.dropFirst(descarga.partesUnidas)
        if let mayor = pendientes.map(\.tamano).max(), let libres = espacioLibre() {
            let restantes = m.tamano - descarga.bytes
            let necesarios = restantes + mayor + holgura
            guard libres >= necesarios else { throw Fallo.sinEspacio(necesarios: necesarios, libres: libres) }
        }
        return descarga
    }

    /// Nunca truncar al abrir ni seguir un enlace en lugar del parcial.
    private func abrirParcial(crear: Bool) throws -> FileHandle {
        let opciones = O_RDWR | O_NOFOLLOW | (crear ? O_CREAT : 0)
        let fd = Darwin.open(parcial.path, opciones, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    private mutating func revisarParcial() throws {
        let archivo: FileHandle
        do {
            archivo = try abrirParcial(crear: false)
        } catch let error as POSIXError where error.code == .ENOENT {
            return
        }
        defer { try? archivo.close() }
        let tamano = try archivo.seekToEnd()
        try archivo.seek(toOffset: 0)
        for parte in manifiesto.partes {
            guard UInt64(parte.tamano) <= tamano - UInt64(bytes) else { break }
            do {
                try incorporar(parte, desde: archivo)
            } catch Fallo.parteDanada {
                break
            }
        }
        if UInt64(bytes) != tamano {
            try archivo.truncate(atOffset: UInt64(bytes))
        }
    }

    /// Al retomar solo lee. Al unir, copia cada bloque al parcial. La huella de la ISO avanza únicamente
    /// cuando la parte completa coincide con el manifiesto.
    private mutating func incorporar(_ parte: Parte, desde lector: FileHandle,
                                     copiar: (Data) throws -> Void = { _ in }) throws {
        var total = huella
        var deParte = SHA256()
        var restante = parte.tamano
        while restante > 0 {
            guard let bloque = try lector.read(upToCount: Int(min(restante, 1 << 20))), !bloque.isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
            deParte.update(data: bloque)
            total.update(data: bloque)
            try copiar(bloque)
            restante -= Int64(bloque.count)
        }
        guard Self.hexadecimal(deParte.finalize()) == parte.sha256.lowercased() else {
            throw Fallo.parteDanada(partesUnidas + 1)
        }
        huella = total
        partesUnidas += 1
        bytes += parte.tamano
    }

    /// Si falla la escritura, vuelve al último límite válido. Si también falla el recorte o la app se
    /// cierra en plena copia, retomar vuelve a encontrar ese límite al abrir el parcial.
    mutating func unir(_ temporal: URL, _ indice: Int,
                       escribir: (FileHandle, Data) throws -> Void = { try $0.write(contentsOf: $1) }) throws {
        guard indice == partesUnidas, manifiesto.partes.indices.contains(indice) else { throw Fallo.desordenada }
        let parte = manifiesto.partes[indice]
        let lector = try FileHandle(forReadingFrom: temporal)
        defer { try? lector.close() }
        // Solo necesitamos el descriptor. Si Capsule se cierra a mitad de la copia, macOS liberará
        // el temporal al cerrar el descriptor en vez de dejar otra parte de varios GB en disco.
        try FileManager.default.removeItem(at: temporal)
        guard try lector.seekToEnd() == UInt64(parte.tamano) else { throw Fallo.parteDanada(indice + 1) }
        try lector.seek(toOffset: 0)
        let escritor = try abrirParcial(crear: bytes == 0)
        defer { try? escritor.close() }
        guard try escritor.seekToEnd() == UInt64(bytes) else { throw Fallo.desordenada }

        var siguiente = self
        do {
            try siguiente.incorporar(parte, desde: lector) { try escribir(escritor, $0) }
            try escritor.synchronize()
        } catch {
            try escritor.truncate(atOffset: UInt64(bytes))
            throw error
        }
        self = siguiente
    }
}

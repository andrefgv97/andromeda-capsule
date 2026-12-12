import CryptoKit
import Foundation

/// Prueba la misma reanudación que usa la app, sin red ni datos del usuario.
@main
enum PruebaDescarga {
    struct Fallo: Error, CustomStringConvertible {
        let description: String
    }

    static func comprobar(_ cumple: Bool, _ mensaje: String) throws {
        if !cumple { throw Fallo(description: mensaje) }
    }

    static func huella(_ datos: Data) -> String {
        SHA256.hash(data: datos).map { String(format: "%02x", $0) }.joined()
    }

    static func main() {
        do {
            try probar()
        } catch {
            FileHandle.standardError.write(Data("Fallo en la prueba de descarga: \(error)\n".utf8))
            exit(1)
        }
    }

    static func probar() throws {
        let fm = FileManager.default
        let carpeta = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: carpeta, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: carpeta) }
        let parcial = carpeta.appendingPathComponent("prueba.iso.parcial")
        let temporal = carpeta.appendingPathComponent("parte.tmp")

        let datos = [Data("abcdefg".utf8), Data("HIJKL".utf8), Data([0, 1, 255])]
        let limites = [0, 7, 12, 15]
        let iso = Data(datos.joined())
        let partes = datos.enumerated().map { i, bloque in
            DescargaISO.Parte(archivo: "parte-\(i)", tamano: Int64(bloque.count), sha256: huella(bloque).uppercased())
        }
        let m = DescargaISO.Manifiesto(nombre: "Prueba", version: "1", arquitectura: "aarch64",
                                       archivo: "prueba.iso", tamano: Int64(iso.count), sha256: huella(iso), partes: partes)

        try comprobar(m.tamanosValidos, "Rechazó el manifiesto de prueba")

        func verificar(_ descarga: DescargaISO, _ n: Int, _ caso: String) throws {
            let esperado = iso.prefix(limites[n])
            let contenido = fm.fileExists(atPath: parcial.path) ? try Data(contentsOf: parcial) : Data()
            try comprobar(descarga.partesUnidas == n, "\(caso): esperaba \(n) partes, recibí \(descarga.partesUnidas)")
            try comprobar(descarga.bytes == Int64(esperado.count), "\(caso): conteo de bytes incorrecto")
            try comprobar(contenido == esperado, "\(caso): el archivo no contiene exactamente el prefijo válido")
            try comprobar(descarga.sha256 == huella(esperado), "\(caso): SHA-256 del prefijo incorrecto")
        }

        func recuperar(_ restos: Data, _ n: Int, _ caso: String) throws {
            try restos.write(to: parcial)
            let primera = try DescargaISO.retomar(parcial, m) { nil }
            try verificar(primera, n, caso)
            var descarga = try DescargaISO.retomar(parcial, m) { n == partes.count ? 0 : Int64.max }
            try verificar(descarga, n, "\(caso), segundo intento")
            for i in n..<partes.count {
                try datos[i].write(to: temporal)
                try descarga.unir(temporal, i)
                try verificar(descarga, i + 1, "\(caso), tras unir la parte \(i + 1)")
            }
        }

        try verificar(DescargaISO.retomar(parcial, m) { nil }, 0, "Sin archivo anterior")
        for corte in 0...iso.count {
            let completas = limites.dropFirst().filter { $0 <= corte }.count
            try recuperar(iso.prefix(corte), completas, "Corte tras \(corte) bytes")
        }
        try recuperar(iso + Data([77, 88]), partes.count, "Bytes sobrantes al final de la ISO")
        print("OK: todos los cortes, segunda reanudación y SHA-256 hasta la ISO completa")

        // Una parte válida después de una dañada no pertenece al prefijo recuperable.
        for i in partes.indices {
            var danada = iso
            danada[limites[i]] ^= 1
            try recuperar(danada, i, "Corrupción en la parte \(i + 1)")
            if i < partes.count - 1 {
                try recuperar(danada.dropLast(), i, "Corrupción en la parte \(i + 1) y última parte incompleta")
            }
        }
        print("OK: corrupción de cada parte y corrupción seguida de una escritura incompleta")

        // Quedan 5 + 3 bytes y un temporal de 5. Los 4 bytes incompletos deben haberse recortado.
        try iso.prefix(11).write(to: parcial)
        let necesarios: Int64 = 512 * 1024 * 1024 + 8 + 5
        var recortado = false
        do {
            _ = try DescargaISO.retomar(parcial, m) {
                recortado = (try? Data(contentsOf: parcial)) == datos[0]
                return necesarios - 1
            }
            throw Fallo(description: "Aceptó reanudar con un byte menos de lo necesario")
        } catch DescargaISO.Fallo.sinEspacio(let pedido, let libre) {
            try comprobar(pedido == necesarios && libre == necesarios - 1, "Cálculo de espacio incorrecto")
        }
        try comprobar(recortado, "Se consultó el espacio antes de recortar el parcial")
        var descarga = try DescargaISO.retomar(parcial, m) { necesarios }
        try verificar(descarga, 1, "Espacio justo")

        for contenido in [Data("larga!".utf8), Data("mal".utf8), Data("hijkl".utf8)] {
            try contenido.write(to: temporal)
            do {
                try descarga.unir(temporal, 1)
                throw Fallo(description: "Aceptó un temporal con tamaño o SHA-256 incorrectos")
            } catch DescargaISO.Fallo.parteDanada(2) {
                try verificar(descarga, 1, "Rechazo de una parte dañada al unir")
            }
        }
        print("OK: partes nuevas de tamaño o SHA-256 incorrectos")

        try datos[1].write(to: temporal)
        do {
            try descarga.unir(temporal, 1) { archivo, bloque in
                try comprobar(!fm.fileExists(atPath: temporal.path), "El temporal quedó en disco durante la copia")
                try archivo.write(contentsOf: bloque.prefix(2))
                throw POSIXError(.ENOSPC)
            }
            throw Fallo(description: "No propagó ENOSPC al unir la segunda parte")
        } catch let error as POSIXError where error.code == .ENOSPC {
            try verificar(descarga, 1, "Disco lleno durante la escritura")
        }
        descarga = try DescargaISO.retomar(parcial, m) { necesarios }
        try datos[1].write(to: temporal)
        try descarga.unir(temporal, 1)
        try verificar(descarga, 2, "Reintento después de ENOSPC")
        print("OK: espacio insuficiente, umbral exacto y disco lleno al escribir")
    }
}

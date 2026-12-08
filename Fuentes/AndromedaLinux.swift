import AppKit
import CryptoKit
import Foundation
import SwiftUI

/// Andromeda Linux, la distro de Andromeda Phantom (repo andrefgv97/andromeda-linux), descargada desde la app.
///
/// La ISO pesa varios GB y GitHub Releases solo acepta archivos de menos de 2 GiB, así que se publica en partes, con
/// un manifiesto por arquitectura (`andromeda-linux-<versión>-<arquitectura>.json`) que da el tamaño y la huella
/// SHA-256 de la ISO entera y de cada parte. La app pregunta a GitHub por la última versión publicada, baja las partes
/// una tras otra, revisa cada una al unirla y revisa la ISO completa antes de darla por buena. Si la descarga se
/// corta, la siguiente vez sigue desde la última parte completa.
final class AndromedaLinux: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let compartido = AndromedaLinux()
    static let repositorio = "andrefgv97/andromeda-linux"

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
    }

    enum Estado: Equatable {
        /// Todavía no se ha preguntado a GitHub.
        case sinRevisar
        case buscando
        /// Se sabe cuál es la última versión (y si ya está en esta Mac).
        case revisado
        /// Bajando la parte `parte` (desde 0); `hecho` son los bytes de la ISO que ya llegaron.
        case descargando(parte: Int, hecho: Int64)
        /// Revisando la parte que acaba de llegar y pegándola a las anteriores.
        case uniendo(parte: Int, hecho: Int64)
        /// Revisando la ISO completa, o lo que quedó de una descarga anterior.
        case revisando
        case falla(String)
    }

    @Published private(set) var estado: Estado = .sinRevisar
    /// La última versión publicada para la arquitectura de esta Mac.
    @Published private(set) var manifiesto: Manifiesto?
    /// La ISO más nueva que ya está descargada y revisada en esta Mac.
    @Published private(set) var isoLocal: URL?

    /// La cápsula que pidió la descarga: al terminar se le conecta la ISO, si sigue sin una.
    var capsulaPendiente: UUID?

    private var urlsPartes: [URL] = []
    private var sesion: URLSession?
    private var tarea: URLSessionDownloadTask?
    /// Cambia al empezar o cancelar: lo que termina en otra cola revisa que siga siendo el mismo intento.
    private var intento = 0
    /// Bytes de la ISO antes de la parte que se está bajando, y los últimos que se publicaron.
    private var base: Int64 = 0
    private var publicado: Int64 = 0

    private let cola = DispatchQueue(label: "andromeda.linux.descarga", qos: .userInitiated)
    // Solo se tocan en `cola`.
    private var huellaTotal = SHA256()
    private var partesUnidas = 0

    /// El nombre de la arquitectura de esta Mac como lo usa Andromeda Linux.
    static let arquitectura: String = {
        #if arch(arm64)
        return "aarch64"
        #else
        return "x86_64"
        #endif
    }()

    static let agente = "AndromedaCapsule/"
        + ((Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "")

    /// Donde quedan las ISOs descargadas, junto a Capsulas y Motores.
    static var carpeta: URL {
        Rutas.raiz.deletingLastPathComponent().appendingPathComponent("ISOs", isDirectory: true)
    }

    private static let prefijo = "andromeda-linux-"
    private static var sufijo: String { "-\(arquitectura).iso" }

    override init() {
        super.init()
        isoLocal = AndromedaLinux.buscarLocal()
    }

    // MARK: - Lo que hay en esta Mac

    static func version(de iso: URL) -> String {
        let nombre = iso.lastPathComponent
        guard nombre.hasPrefix(prefijo), nombre.hasSuffix(sufijo) else { return nombre }
        return String(nombre.dropFirst(prefijo.count).dropLast(sufijo.count))
    }

    /// La ISO completa más nueva para esta arquitectura (las a medias terminan en «.parcial»).
    static func buscarLocal() -> URL? {
        let archivos = (try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? []
        return archivos
            .filter { $0.lastPathComponent.hasPrefix(prefijo) && $0.lastPathComponent.hasSuffix(sufijo) }
            .max { Actualizador.esMasNueva(version(de: $1), que: version(de: $0)) }
    }

    var versionLocal: String? { isoLocal.map { AndromedaLinux.version(de: $0) } }

    /// Si GitHub tiene una versión que no está en esta Mac.
    var hayVersionNueva: Bool {
        guard let manifiesto else { return false }
        guard let local = versionLocal else { return true }
        return Actualizador.esMasNueva(manifiesto.version, que: local)
    }

    var ocupado: Bool {
        switch estado {
        case .buscando, .descargando, .uniendo, .revisando: return true
        default: return false
        }
    }

    // MARK: - Preguntar a GitHub

    /// Busca la última versión publicada y su manifiesto. Sin `forzar`, solo la primera vez.
    ///
    /// Primero por la página de GitHub (`releases/latest` lleva a la etiqueta, y los archivos se piden por su nombre),
    /// que no tiene el límite de 60 consultas por hora de la API sin llave; si eso no basta, por la API.
    func revisar(forzar: Bool = false) {
        guard !ModoPrueba.activo, !ocupado else { return }
        if case .revisado = estado, !forzar { return }
        guard let url = URL(string: "https://github.com/\(AndromedaLinux.repositorio)/releases/latest") else { return }
        estado = .buscando
        var peticion = URLRequest(url: url)
        peticion.httpMethod = "HEAD"
        peticion.setValue(AndromedaLinux.agente, forHTTPHeaderField: "User-Agent")
        peticion.timeoutInterval = 30
        URLSession.shared.dataTask(with: peticion) { [weak self] _, respuesta, error in
            guard let self else { return }
            let http = respuesta as? HTTPURLResponse
            // Con una versión publicada, GitHub redirige a …/releases/tag/<etiqueta>.
            if error == nil, http?.statusCode == 200, let final = http?.url,
               final.pathComponents.dropLast().last == "tag" {
                self.buscarManifiesto(etiqueta: final.lastPathComponent)
            } else {
                self.revisarPorAPI()
            }
        }.resume()
    }

    private static func enRuta(_ texto: String) -> String {
        texto.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? texto
    }

    /// El manifiesto de la etiqueta, por su nombre (andromeda-linux-<versión>-<arquitectura>.json, con la versión de
    /// la etiqueta sin la «v»). Si no está con ese nombre, lo busca por la API.
    private func buscarManifiesto(etiqueta: String) {
        let version = etiqueta.hasPrefix("v") ? String(etiqueta.dropFirst()) : etiqueta
        let base = "https://github.com/\(AndromedaLinux.repositorio)/releases/download/\(AndromedaLinux.enRuta(etiqueta))/"
        guard let url = URL(string: base + AndromedaLinux.enRuta("andromeda-linux-\(version)-\(AndromedaLinux.arquitectura).json")) else {
            revisarPorAPI()
            return
        }
        var peticion = URLRequest(url: url)
        peticion.setValue(AndromedaLinux.agente, forHTTPHeaderField: "User-Agent")
        peticion.timeoutInterval = 30
        URLSession.shared.dataTask(with: peticion) { [weak self] datos, respuesta, error in
            guard let self else { return }
            let codigo = (respuesta as? HTTPURLResponse)?.statusCode ?? 0
            if error == nil && codigo == 404 {
                self.revisarPorAPI()
                return
            }
            self.recibirManifiesto(datos: datos, codigo: codigo, error: error) { nombre in
                URL(string: base + AndromedaLinux.enRuta(nombre))
            }
        }.resume()
    }

    private func revisarPorAPI() {
        guard let url = URL(string: "https://api.github.com/repos/\(AndromedaLinux.repositorio)/releases/latest") else { return }
        var peticion = URLRequest(url: url)
        peticion.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        peticion.setValue(AndromedaLinux.agente, forHTTPHeaderField: "User-Agent")
        peticion.timeoutInterval = 30
        URLSession.shared.dataTask(with: peticion) { [weak self] datos, respuesta, error in
            let codigo = (respuesta as? HTTPURLResponse)?.statusCode ?? 0
            self?.recibirVersion(datos: datos, codigo: codigo, error: error)
        }.resume()
    }

    private struct Publicada: Decodable {
        struct Archivo: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let assets: [Archivo]
    }

    private func recibirVersion(datos: Data?, codigo: Int, error: Error?) {
        let a = Ajustes.compartidos
        if let error {
            fallar(a.t("No pude conectarme con GitHub: ", "Couldn't reach GitHub: ") + error.localizedDescription)
            return
        }
        switch codigo {
        case 200:
            break
        case 404:
            fallar(a.t("Andromeda Linux todavía no tiene una versión publicada en GitHub.",
                       "Andromeda Linux doesn't have a published version on GitHub yet."))
            return
        case 403, 429:
            fallar(a.t("GitHub pidió esperar un rato antes de volver a preguntar.",
                       "GitHub asked to wait a while before asking again."))
            return
        default:
            fallar(a.t("GitHub respondió con el código \(codigo).", "GitHub answered with code \(codigo)."))
            return
        }
        guard let datos, let publicada = try? JSONDecoder().decode(Publicada.self, from: datos) else {
            fallar(a.t("No entendí la respuesta de GitHub.", "Couldn't read GitHub's answer."))
            return
        }
        let arquitectura = AndromedaLinux.arquitectura
        guard let archivo = publicada.assets.first(where: {
                  $0.name.hasPrefix(AndromedaLinux.prefijo) && $0.name.hasSuffix("-\(arquitectura).json")
              }),
              let url = URL(string: archivo.browser_download_url) else {
            fallar(a.t("La versión \(publicada.tag_name) de Andromeda Linux no trae ISO para esta Mac (\(arquitectura)).",
                       "Andromeda Linux \(publicada.tag_name) has no ISO for this Mac (\(arquitectura))."))
            return
        }
        var peticion = URLRequest(url: url)
        peticion.setValue(AndromedaLinux.agente, forHTTPHeaderField: "User-Agent")
        peticion.timeoutInterval = 30
        URLSession.shared.dataTask(with: peticion) { [weak self] datos, respuesta, error in
            let codigo = (respuesta as? HTTPURLResponse)?.statusCode ?? 0
            self?.recibirManifiesto(datos: datos, codigo: codigo, error: error) { nombre in
                publicada.assets.first(where: { $0.name == nombre }).flatMap { URL(string: $0.browser_download_url) }
            }
        }.resume()
    }

    /// Revisa el manifiesto. `urlDe` da la dirección de cada parte por su nombre.
    private func recibirManifiesto(datos: Data?, codigo: Int, error: Error?, urlDe: (String) -> URL?) {
        let a = Ajustes.compartidos
        let malo = a.t("El manifiesto de Andromeda Linux no está completo, así que no lo usé.",
                       "Andromeda Linux's manifest isn't complete, so I didn't use it.")
        if let error {
            fallar(a.t("No pude bajar el manifiesto de Andromeda Linux: ", "Couldn't download Andromeda Linux's manifest: ")
                   + error.localizedDescription)
            return
        }
        guard codigo == 200, let datos, let manifiesto = try? JSONDecoder().decode(Manifiesto.self, from: datos) else {
            fallar(malo)
            return
        }
        // Los nombres se usan como nombres de archivo y en direcciones: nada de carpetas ni nombres raros.
        func seguro(_ nombre: String) -> Bool {
            !nombre.isEmpty && !nombre.contains("/") && !nombre.contains("\\") && !nombre.hasPrefix(".")
        }
        let nombreSeguro = seguro(manifiesto.archivo)
            && manifiesto.archivo.hasPrefix(AndromedaLinux.prefijo) && manifiesto.archivo.hasSuffix(AndromedaLinux.sufijo)
        let suma = manifiesto.partes.reduce(Int64(0)) { $0 + $1.tamano }
        let huellas = ([manifiesto.sha256] + manifiesto.partes.map(\.sha256)).allSatisfy(AndromedaLinux.esHuella)
        let urls = manifiesto.partes.compactMap { seguro($0.archivo) ? urlDe($0.archivo) : nil }
        guard nombreSeguro, manifiesto.arquitectura == AndromedaLinux.arquitectura, !manifiesto.partes.isEmpty,
              manifiesto.partes.allSatisfy({ $0.tamano > 0 }), suma == manifiesto.tamano, huellas,
              urls.count == manifiesto.partes.count else {
            fallar(malo)
            return
        }
        DispatchQueue.main.async {
            self.manifiesto = manifiesto
            self.urlsPartes = urls
            self.isoLocal = AndromedaLinux.buscarLocal()
            self.estado = .revisado
        }
    }

    private static func esHuella(_ texto: String) -> Bool {
        texto.count == 64 && texto.allSatisfy { $0.isHexDigit }
    }

    private func fallar(_ mensaje: String) {
        DispatchQueue.main.async { self.estado = .falla(mensaje) }
    }

    // MARK: - Descargar

    private static func destino(_ m: Manifiesto) -> URL { carpeta.appendingPathComponent(m.archivo) }
    private static func parcial(_ m: Manifiesto) -> URL { carpeta.appendingPathComponent(m.archivo + ".parcial") }

    static func tamano(_ url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private static func hexadecimal(_ huella: SHA256.Digest) -> String {
        huella.map { String(format: "%02x", $0) }.joined()
    }

    /// Los bytes de las primeras `cuantas` partes.
    static func antesDe(_ cuantas: Int, _ m: Manifiesto) -> Int64 {
        m.partes.prefix(cuantas).reduce(Int64(0)) { $0 + $1.tamano }
    }

    /// Baja la última versión. `capsula`: a cuál conectarle la ISO al terminar.
    func descargar(para capsula: UUID? = nil) {
        let a = Ajustes.compartidos
        if let capsula { capsulaPendiente = capsula }
        guard !ocupado else { return }
        guard let m = manifiesto, urlsPartes.count == m.partes.count else {
            revisar(forzar: true)
            return
        }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: AndromedaLinux.carpeta, withIntermediateDirectories: true)
        } catch {
            estado = .falla(error.localizedDescription)
            return
        }
        // Lo que quede a medias de otras versiones ya no sirve.
        let parcial = AndromedaLinux.parcial(m)
        let archivos = (try? fm.contentsOfDirectory(at: AndromedaLinux.carpeta, includingPropertiesForKeys: nil)) ?? []
        for otro in archivos where otro.lastPathComponent.hasSuffix(".parcial") && otro.lastPathComponent != parcial.lastPathComponent {
            try? fm.removeItem(at: otro)
        }
        // Caben la ISO entera y una parte suelta (la que se está revisando), con medio GB de holgura.
        let yaBajado: Int64 = AndromedaLinux.tamano(parcial)
        let parteMayor: Int64 = m.partes.map { $0.tamano }.max() ?? 0
        let holgura: Int64 = 512 * 1024 * 1024
        let falta: Int64 = m.tamano - yaBajado + parteMayor + holgura
        let valores = try? AndromedaLinux.carpeta.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let libres = valores?.volumeAvailableCapacityForImportantUsage, libres < falta {
            estado = .falla(a.t("Para descargar Andromeda Linux hacen falta \(Formato.bytes(falta)) libres en esta Mac, y hay \(Formato.bytes(libres)).",
                                "Downloading Andromeda Linux needs \(Formato.bytes(falta)) free on this Mac, and there's \(Formato.bytes(libres))."))
            return
        }
        intento += 1
        let esteIntento = intento
        estado = .revisando
        cola.async {
            // Si quedó algo de una descarga anterior, se revisan sus partes y se sigue desde ahí.
            let (unidas, huella) = AndromedaLinux.retomar(parcial, m)
            self.partesUnidas = unidas
            self.huellaTotal = huella
            DispatchQueue.main.async {
                guard esteIntento == self.intento else { return }
                self.bajarParte(unidas)
            }
        }
    }

    /// Revisa lo que quedó de una descarga anterior: devuelve cuántas partes completas y buenas hay (lo demás se
    /// corta) y la huella de la ISO hasta ahí. Corre en `cola`.
    private static func retomar(_ parcial: URL, _ m: Manifiesto) -> (Int, SHA256) {
        let fm = FileManager.default
        let tamano = AndromedaLinux.tamano(parcial)
        var total = SHA256()
        guard tamano > 0, !m.partes.isEmpty else {
            try? fm.removeItem(at: parcial)
            return (0, total)
        }
        guard let cuantas = (1...m.partes.count).first(where: { antesDe($0, m) == tamano }),
              let lector = try? FileHandle(forReadingFrom: parcial) else {
            try? fm.removeItem(at: parcial)
            return (0, total)
        }
        defer { try? lector.close() }
        for (indice, parte) in m.partes.prefix(cuantas).enumerated() {
            let antes = total
            var dePartes = SHA256()
            var restante = parte.tamano
            while restante > 0 {
                guard let bloque = try? lector.read(upToCount: Int(min(restante, 1 << 20))), !bloque.isEmpty else { break }
                dePartes.update(data: bloque)
                total.update(data: bloque)
                restante -= Int64(bloque.count)
            }
            if restante != 0 || hexadecimal(dePartes.finalize()) != parte.sha256.lowercased() {
                if let escritor = try? FileHandle(forWritingTo: parcial) {
                    try? escritor.truncate(atOffset: UInt64(antesDe(indice, m)))
                    try? escritor.close()
                }
                return (indice, antes)
            }
        }
        return (cuantas, total)
    }

    private func bajarParte(_ indice: Int) {
        guard let m = manifiesto else { return }
        guard indice < m.partes.count else {
            terminar(m)
            return
        }
        base = AndromedaLinux.antesDe(indice, m)
        publicado = base
        estado = .descargando(parte: indice, hecho: base)
        let configuracion = URLSessionConfiguration.ephemeral
        configuracion.timeoutIntervalForRequest = 60
        configuracion.timeoutIntervalForResource = 6 * 3600
        let sesion = URLSession(configuration: configuracion, delegate: self, delegateQueue: nil)
        var peticion = URLRequest(url: urlsPartes[indice])
        peticion.setValue(AndromedaLinux.agente, forHTTPHeaderField: "User-Agent")
        let tarea = sesion.downloadTask(with: peticion)
        tarea.taskDescription = String(indice)
        self.sesion = sesion
        self.tarea = tarea
        tarea.resume()
    }

    /// Detiene la descarga. Las partes completas se quedan: la siguiente vez sigue desde ahí.
    func cancelar() {
        intento += 1
        tarea?.cancel()
        sesion?.invalidateAndCancel()
        tarea = nil
        sesion = nil
        capsulaPendiente = nil
        estado = manifiesto == nil ? .sinRevisar : .revisado
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        DispatchQueue.main.async {
            guard downloadTask === self.tarea, case .descargando(let parte, _) = self.estado else { return }
            let hecho = self.base + totalBytesWritten
            // Unas cuantas veces por segundo bastan.
            guard hecho - self.publicado >= 4 * 1024 * 1024 else { return }
            self.publicado = hecho
            self.estado = .descargando(parte: parte, hecho: hecho)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let a = Ajustes.compartidos
        let codigo = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let indice = Int(downloadTask.taskDescription ?? "") ?? -1
        guard codigo == 200, indice >= 0 else {
            fallar(a.t("GitHub respondió \(codigo) al descargar la parte \(indice + 1) de Andromeda Linux.",
                       "GitHub answered \(codigo) while downloading part \(indice + 1) of Andromeda Linux."))
            return
        }
        // El archivo temporal se borra en cuanto esta función regresa: se mueve antes.
        let temporal = AndromedaLinux.carpeta.appendingPathComponent("parte-\(UUID().uuidString).tmp")
        do {
            try FileManager.default.moveItem(at: location, to: temporal)
        } catch {
            fallar(error.localizedDescription)
            return
        }
        DispatchQueue.main.async {
            guard downloadTask === self.tarea, let m = self.manifiesto else {
                try? FileManager.default.removeItem(at: temporal)
                return
            }
            let esteIntento = self.intento
            self.estado = .uniendo(parte: indice, hecho: AndromedaLinux.antesDe(indice + 1, m))
            self.cola.async {
                let falla = self.unir(temporal, indice, m)
                try? FileManager.default.removeItem(at: temporal)
                DispatchQueue.main.async {
                    guard esteIntento == self.intento else { return }
                    if let falla {
                        self.estado = .falla(falla)
                    } else {
                        self.bajarParte(indice + 1)
                    }
                }
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        guard let error, (error as NSError).code != NSURLErrorCancelled else { return }
        let a = Ajustes.compartidos
        DispatchQueue.main.async {
            guard task === self.tarea else { return }
            self.tarea = nil
            self.sesion = nil
            self.estado = .falla(a.t("Se cortó la descarga de Andromeda Linux: \(error.localizedDescription) Al intentarlo otra vez, sigue desde la última parte completa.",
                                     "Andromeda Linux's download was cut off: \(error.localizedDescription) Trying again continues from the last complete part."))
        }
    }

    /// Revisa la parte que llegó y la pega al final de las anteriores. Devuelve el problema, o nil. Corre en `cola`.
    private func unir(_ temporal: URL, _ indice: Int, _ m: Manifiesto) -> String? {
        let a = Ajustes.compartidos
        let parte = m.partes[indice]
        let parcial = AndromedaLinux.parcial(m)
        let fm = FileManager.default
        guard indice == partesUnidas, AndromedaLinux.tamano(parcial) == AndromedaLinux.antesDe(indice, m) else {
            return a.t("La descarga de Andromeda Linux se desordenó. Inténtalo otra vez.",
                       "Andromeda Linux's download got out of order. Try again.")
        }
        if !fm.fileExists(atPath: parcial.path) {
            fm.createFile(atPath: parcial.path, contents: nil)
        }
        guard let lector = try? FileHandle(forReadingFrom: temporal),
              let escritor = try? FileHandle(forWritingTo: parcial) else {
            return a.t("No pude abrir la descarga de Andromeda Linux.", "Couldn't open Andromeda Linux's download.")
        }
        defer {
            try? lector.close()
            try? escritor.close()
        }
        let inicio = UInt64(AndromedaLinux.antesDe(indice, m))
        var dePartes = SHA256()
        var total = huellaTotal
        var escritos: Int64 = 0
        do {
            try escritor.seek(toOffset: inicio)
            while let bloque = try lector.read(upToCount: 1 << 20), !bloque.isEmpty {
                dePartes.update(data: bloque)
                total.update(data: bloque)
                try escritor.write(contentsOf: bloque)
                escritos += Int64(bloque.count)
            }
        } catch {
            try? escritor.truncate(atOffset: inicio)
            return error.localizedDescription
        }
        guard escritos == parte.tamano, AndromedaLinux.hexadecimal(dePartes.finalize()) == parte.sha256.lowercased() else {
            try? escritor.truncate(atOffset: inicio)
            return a.t("La parte \(indice + 1) de Andromeda Linux llegó dañada y no la usé. Inténtalo otra vez.",
                       "Part \(indice + 1) of Andromeda Linux arrived damaged and I didn't use it. Try again.")
        }
        huellaTotal = total
        partesUnidas = indice + 1
        return nil
    }

    /// Todas las partes están: revisa la ISO entera y la deja con su nombre.
    private func terminar(_ m: Manifiesto) {
        let a = Ajustes.compartidos
        let esteIntento = intento
        tarea = nil
        sesion = nil
        estado = .revisando
        cola.async {
            let parcial = AndromedaLinux.parcial(m)
            let destino = AndromedaLinux.destino(m)
            let fm = FileManager.default
            var falla: String?
            if AndromedaLinux.tamano(parcial) != m.tamano
                || AndromedaLinux.hexadecimal(self.huellaTotal.finalize()) != m.sha256.lowercased() {
                try? fm.removeItem(at: parcial)
                falla = a.t("La ISO de Andromeda Linux no pasó la revisión, así que la borré. Inténtalo otra vez.",
                            "Andromeda Linux's ISO didn't pass the check, so I deleted it. Try again.")
            } else {
                do {
                    if fm.fileExists(atPath: destino.path) {
                        try fm.removeItem(at: destino)
                    }
                    try fm.moveItem(at: parcial, to: destino)
                } catch {
                    falla = error.localizedDescription
                }
            }
            self.partesUnidas = 0
            self.huellaTotal = SHA256()
            DispatchQueue.main.async {
                guard esteIntento == self.intento else { return }
                if let falla {
                    self.estado = .falla(falla)
                    return
                }
                self.isoLocal = destino
                self.estado = .revisado
                self.conectarAPendiente(destino)
                self.borrarAnteriores(menos: destino)
            }
        }
    }

    /// Conecta la ISO a la cápsula que pidió la descarga, si sigue en tierra y sin ISO.
    private func conectarAPendiente(_ iso: URL) {
        guard let id = capsulaPendiente else { return }
        capsulaPendiente = nil
        let biblioteca = Biblioteca.compartida
        guard let control = biblioteca.control(id), !control.config.esWindows, control.config.rutaISO == nil,
              !control.ocupada, !control.tieneEstadoGuardado else { return }
        var config = control.config
        config.rutaISO = iso.path
        biblioteca.actualizar(config)
    }

    /// Borra las versiones anteriores que ninguna cápsula usa.
    private func borrarAnteriores(menos actual: URL) {
        let usadas = Set(Biblioteca.compartida.capsulas.compactMap(\.rutaISO))
        let fm = FileManager.default
        let archivos = (try? fm.contentsOfDirectory(at: AndromedaLinux.carpeta, includingPropertiesForKeys: nil)) ?? []
        for archivo in archivos where archivo.lastPathComponent.hasPrefix(AndromedaLinux.prefijo)
            && archivo.lastPathComponent.hasSuffix(AndromedaLinux.sufijo)
            && archivo.lastPathComponent != actual.lastPathComponent
            && !usadas.contains(archivo.path) {
            try? fm.removeItem(at: archivo)
        }
    }

    // MARK: - Prueba automática

    /// Solo para la prueba automática de GitHub: un estado de muestra, sin preguntar a GitHub.
    func simular(_ nuevo: Estado, descargada: Bool = false) {
        guard ModoPrueba.activo else { return }
        let arquitectura = AndromedaLinux.arquitectura
        let partes = (1...3).map { Parte(archivo: "andromeda-linux-0.1-\(arquitectura).iso.part0\($0)",
                                          tamano: $0 < 3 ? 1_992_294_400 : 1_821_048_832,
                                          sha256: String(repeating: "0", count: 64)) }
        manifiesto = Manifiesto(nombre: "Andromeda Linux", version: "0.1", arquitectura: arquitectura,
                                archivo: "andromeda-linux-0.1-\(arquitectura).iso", tamano: 5_805_637_632,
                                sha256: String(repeating: "0", count: 64), partes: partes)
        isoLocal = descargada ? AndromedaLinux.carpeta.appendingPathComponent("andromeda-linux-0.1-\(arquitectura).iso") : nil
        estado = nuevo
    }
}

/// Andromeda Linux en la lista de prevuelo y en el formulario: buscar la última versión, descargarla y usarla.
struct DescargaAndromedaLinux: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject private var linux = AndromedaLinux.compartido
    /// La cápsula a la que se le conecta la ISO al terminar la descarga.
    let capsula: UUID
    /// En el formulario el botón principal es «Crear cápsula»: aquí los botones van sin destacar.
    var destacado = true
    /// Conecta una ISO ya descargada (a la cápsula o al borrador del formulario).
    let usar: (URL) -> Void

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ParcheMision(nombre: "Andromeda Linux", tamano: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Andromeda Linux")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tema.texto)
                    Text(a.t("La distro de Andromeda Phantom, para \(AndromedaLinux.arquitectura)",
                             "Andromeda Phantom's distro, for \(AndromedaLinux.arquitectura)"))
                        .font(.system(size: 11))
                        .foregroundStyle(tema.textoSuave)
                }
            }
            contenido
        }
        .onAppear { linux.revisar() }
    }

    @ViewBuilder
    private var contenido: some View {
        let a = ajustes
        let tema = a.tema
        switch linux.estado {
        case .descargando(let parte, let hecho), .uniendo(let parte, let hecho):
            if let m = linux.manifiesto {
                ProgressView(value: Double(hecho), total: Double(max(m.tamano, 1)))
                    .tint(tema.acento)
                HStack(spacing: 10) {
                    Text(textoProgreso(parte: parte, hecho: hecho, m: m))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(tema.texto)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(a.t("Cancelar", "Cancel")) { linux.cancelar() }
                        .buttonStyle(EstiloBotonConsola(tono: .normal))
                }
            }
        case .revisando:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(a.t("Revisando la ISO…", "Checking the ISO…"))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
            }
        default:
            if let iso = linux.isoLocal {
                Text(a.t("La versión \(linux.versionLocal ?? "") ya está en esta Mac, revisada.",
                         "Version \(linux.versionLocal ?? "") is already on this Mac, checked."))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                Button(a.t("Usar Andromeda Linux \(linux.versionLocal ?? "")", "Use Andromeda Linux \(linux.versionLocal ?? "")")) {
                    usar(iso)
                }
                .buttonStyle(EstiloBotonConsola(tono: destacado ? .principal : .normal))
            }
            if linux.hayVersionNueva, let m = linux.manifiesto {
                Text(linux.isoLocal == nil
                     ? a.t("Versión \(m.version) · \(Formato.bytes(m.tamano)). Se descarga de GitHub en \(m.partes.count) partes, se revisa y se conecta sola a esta cápsula. Si se corta, sigue desde la última parte completa.",
                           "Version \(m.version) · \(Formato.bytes(m.tamano)). It downloads from GitHub in \(m.partes.count) parts, gets checked and attaches itself to this capsule. If it's cut off, it continues from the last complete part.")
                     : a.t("Hay una versión nueva: \(m.version) (\(Formato.bytes(m.tamano))).",
                           "There's a new version: \(m.version) (\(Formato.bytes(m.tamano)))."))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                Button(a.t("Descargar Andromeda Linux \(m.version)", "Download Andromeda Linux \(m.version)")) {
                    linux.descargar(para: capsula)
                }
                .buttonStyle(EstiloBotonConsola(tono: linux.isoLocal == nil && destacado ? .principal : .normal))
            }
            switch linux.estado {
            case .buscando:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(a.t("Buscando la última versión en GitHub…", "Looking for the latest version on GitHub…"))
                        .font(.system(size: 12))
                        .foregroundStyle(tema.textoSuave)
                }
            case .falla(let mensaje):
                Text(mensaje)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(tema.peligro)
                    .fixedSize(horizontal: false, vertical: true)
                Button(a.t("Intentar otra vez", "Try again")) {
                    if linux.manifiesto == nil {
                        linux.revisar(forzar: true)
                    } else {
                        linux.descargar(para: capsula)
                    }
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
            case .sinRevisar:
                Button(a.t("Buscar Andromeda Linux", "Look for Andromeda Linux")) {
                    linux.revisar(forzar: true)
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
            default:
                EmptyView()
            }
        }
    }

    private func textoProgreso(parte: Int, hecho: Int64, m: AndromedaLinux.Manifiesto) -> String {
        let a = ajustes
        if case .uniendo = linux.estado {
            return a.t("Revisando la parte \(parte + 1) de \(m.partes.count)…", "Checking part \(parte + 1) of \(m.partes.count)…")
        }
        return a.t("Parte \(parte + 1) de \(m.partes.count) · \(Formato.bytes(hecho)) de \(Formato.bytes(m.tamano))",
                   "Part \(parte + 1) of \(m.partes.count) · \(Formato.bytes(hecho)) of \(Formato.bytes(m.tamano))")
    }
}

// MARK: - Prueba de descarga de verdad (GitHub)

extension AndromedaLinux {
    /// Solo para la prueba manual de GitHub: con CAPSULE_PRUEBA_DESCARGA=<archivo>, la app busca la última versión de
    /// Andromeda Linux, la descarga entera de verdad (cortándola a propósito en la segunda parte, para probar que
    /// sigue desde donde se quedó), revisa la ISO otra vez por su cuenta, escribe el resultado en ese archivo y se
    /// cierra. Devuelve false si la variable no está.
    static func probarDescargaSiSePide() -> Bool {
        guard let ruta = ProcessInfo.processInfo.environment["CAPSULE_PRUEBA_DESCARGA"], !ruta.isEmpty else { return false }
        let linux = AndromedaLinux.compartido
        let inicio = Date()
        var pidio = false
        var corto = false
        var ultimoRegistro = Date.distantPast
        func anotar(_ texto: String) {
            let linea = String(format: "[%5.0f s] ", Date().timeIntervalSince(inicio)) + texto + "\n"
            if let datos = linea.data(using: .utf8), let manejador = FileHandle(forWritingAtPath: ruta + ".log") {
                manejador.seekToEndOfFile()
                manejador.write(datos)
                manejador.closeFile()
            } else {
                try? linea.write(toFile: ruta + ".log", atomically: true, encoding: .utf8)
            }
        }
        func terminar(_ resultado: String) {
            anotar(resultado)
            try? resultado.write(toFile: ruta, atomically: true, encoding: .utf8)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSApp.terminate(nil) }
        }
        anotar("Arquitectura: \(arquitectura). Carpeta: \(carpeta.path)")
        linux.revisar(forzar: true)
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
            if Date().timeIntervalSince(ultimoRegistro) >= 15 {
                ultimoRegistro = Date()
                anotar("Estado: \(linux.estado)")
            }
            if Date().timeIntervalSince(inicio) > 45 * 60 {
                timer.invalidate()
                terminar("falla: se acabó el tiempo (\(linux.estado))")
                return
            }
            switch linux.estado {
            case .revisado where !pidio:
                pidio = true
                guard let m = linux.manifiesto else {
                    timer.invalidate()
                    terminar("falla: sin manifiesto")
                    return
                }
                anotar("Versión \(m.version): \(m.tamano) bytes en \(m.partes.count) partes. Descargando.")
                linux.descargar()
            case .descargando(let parte, let hecho) where parte == 1 && !corto && hecho > AndromedaLinux.antesDe(1, linux.manifiesto!) + 64 * 1024 * 1024:
                corto = true
                anotar("Corto la descarga a propósito en la parte 2 y la retomo.")
                linux.cancelar()
                linux.descargar()
            case .revisado where pidio:
                timer.invalidate()
                guard let m = linux.manifiesto, let iso = linux.isoLocal else {
                    terminar("falla: terminó sin ISO")
                    return
                }
                anotar("Revisando la ISO por mi cuenta…")
                let huella = MotorQEMU.huellaSHA256(iso) ?? ""
                let tamano = AndromedaLinux.tamano(iso)
                if huella == m.sha256.lowercased() && tamano == m.tamano {
                    terminar("ok\nversion: \(m.version)\narquitectura: \(m.arquitectura)\niso: \(iso.path)\ntamano: \(tamano)\nsha256: \(huella)\nretomada: \(corto)")
                } else {
                    terminar("falla: la ISO final no coincide (\(tamano) bytes, \(huella))")
                }
            case .falla(let mensaje):
                timer.invalidate()
                terminar("falla: \(mensaje)")
            default:
                break
            }
        }
        return true
    }
}

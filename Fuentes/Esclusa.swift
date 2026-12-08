import Foundation
import AppKit

/// Un archivo o carpeta que está en la esclusa.
struct Carga: Identifiable, Equatable {
    let url: URL
    let nombre: String
    let esCarpeta: Bool
    let bytes: Int64
    /// Cuándo entró a la esclusa.
    let fecha: Date
    /// La última vez que cambió su contenido.
    let modificada: Date

    var id: String { url.path }

    /// Linux todavía lo está escribiendo: conviene esperar antes de llevárselo.
    var llegando: Bool { Date().timeIntervalSince(modificada) < 2.5 }
}

/// La esclusa de carga de una cápsula: una carpeta que la Mac y Linux ven al mismo tiempo.
/// Lo que sueltas sobre la pantalla de la cápsula se copia aquí y aparece dentro de Linux;
/// lo que Linux guarda aquí aparece en la bandeja de la app, lista para arrastrarla al Finder.
/// En Windows, que solo ve la Mac por la red (SMB), la esclusa es la carpeta Esclusa de la carpeta compartida.
final class Esclusa: ObservableObject {
    /// El nombre con el que Linux encuentra la carpeta (la etiqueta de virtiofs).
    static let etiqueta = "esclusa"

    /// Se pega una sola vez en la Terminal de Linux: conecta la esclusa en cada arranque
    /// y deja un acceso llamado Esclusa en la carpeta personal.
    static let comandoLinux = "sudo mkdir -p /mnt/esclusa; grep -q '^esclusa ' /etc/fstab || "
        + "echo 'esclusa /mnt/esclusa virtiofs defaults,nofail 0 0' | sudo tee -a /etc/fstab; "
        + "sudo mount /mnt/esclusa; ln -sfn /mnt/esclusa ~/Esclusa"

    let idCapsula: UUID
    /// En Windows, dónde está la esclusa (dentro de la carpeta compartida). En Linux, nil: va en el paquete.
    var carpetaPropia: () -> URL? = { nil }
    @Published private(set) var cargas: [Carga] = []
    /// Cuántos archivos se están copiando hacia la esclusa en este momento.
    @Published private(set) var enviando = 0
    @Published var aviso: String?
    @Published var falla: String?

    private var reloj: Timer?
    private let cola = DispatchQueue(label: "com.andromedaphantom.capsule.esclusa", qos: .userInitiated)

    init(idCapsula: UUID) {
        self.idCapsula = idCapsula
    }

    deinit {
        reloj?.invalidate()
    }

    private var a: Ajustes { Ajustes.compartidos }

    // MARK: - La carpeta

    static func ubicacion(_ id: UUID) -> URL {
        Rutas.paquete(id).appendingPathComponent("esclusa", isDirectory: true)
    }

    /// La carpeta de esta esclusa: la del paquete (Linux) o la de la carpeta compartida (Windows).
    var carpeta: URL { carpetaPropia() ?? Esclusa.ubicacion(idCapsula) }

    /// Crea la carpeta si falta, como `preparar(_:)`. En Windows, solo si la carpeta compartida existe.
    private func prepararCarpeta() -> URL? {
        guard let propia = carpetaPropia() else { return Esclusa.preparar(idCapsula) }
        let fm = FileManager.default
        var esCarpeta: ObjCBool = false
        guard fm.fileExists(atPath: propia.deletingLastPathComponent().path, isDirectory: &esCarpeta),
              esCarpeta.boolValue else { return nil }
        do {
            try fm.createDirectory(at: propia, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        return propia
    }

    /// Crea la carpeta si falta. Linux entra con otro número de usuario, así que queda abierta para todos.
    /// Devuelve nil si la cápsula no está a la mano (por ejemplo, su disco está desconectado).
    @discardableResult
    static func preparar(_ id: UUID) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: Rutas.config(id).path) else { return nil }
        let carpeta = ubicacion(id)
        do {
            try fm.createDirectory(at: carpeta, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        try? fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: carpeta.path)
        return carpeta
    }

    /// Lo que hay en la esclusa, lo más nuevo primero.
    private static func listar(_ carpeta: URL) -> [Carga] {
        let claves: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .addedToDirectoryDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: carpeta, includingPropertiesForKeys: claves, options: [.skipsHiddenFiles])) ?? []
        let cargas: [Carga] = urls.map { url in
            let valores = try? url.resourceValues(forKeys: Set(claves))
            let modificada = valores?.contentModificationDate ?? Date.distantPast
            return Carga(
                url: url,
                nombre: url.lastPathComponent,
                esCarpeta: valores?.isDirectory ?? false,
                bytes: Int64(valores?.fileSize ?? 0),
                fecha: valores?.addedToDirectoryDate ?? modificada,
                modificada: modificada)
        }
        return cargas.sorted { una, otra in
            if una.fecha != otra.fecha { return una.fecha > otra.fecha }
            return una.nombre < otra.nombre
        }
    }

    // MARK: - Vigilar lo que llega de Linux

    func empezarAVigilar() {
        recargar()
        guard reloj == nil else { return }
        reloj = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.recargar()
        }
    }

    func dejarDeVigilar() {
        reloj?.invalidate()
        reloj = nil
    }

    func recargar() {
        let carpeta = self.carpeta
        cola.async { [weak self] in
            let nuevas = Esclusa.listar(carpeta)
            DispatchQueue.main.async {
                guard let self = self else { return }
                if nuevas != self.cargas {
                    self.cargas = nuevas
                }
            }
        }
    }

    // MARK: - De la Mac a Linux

    /// Copia archivos o carpetas de la Mac a la esclusa, donde Linux (o Windows) los ve.
    func enviar(_ urls: [URL]) {
        let dentro = carpeta.standardizedFileURL.path + "/"
        let origenes = urls.filter { $0.isFileURL && !$0.standardizedFileURL.path.hasPrefix(dentro) }
        guard !origenes.isEmpty else { return }
        guard let destino = prepararCarpeta() else {
            falla = carpetaPropia() != nil
                ? a.t("No encuentro la carpeta compartida con Windows. Si vive en un disco externo, conéctalo.",
                      "Can't find the folder shared with Windows. If it lives on an external disk, connect it.")
                : a.t("No encuentro la carpeta de esta cápsula. Si vive en un disco externo, conéctalo.",
                      "Can't find this capsule's folder. If it lives on an external disk, connect it.")
            return
        }
        falla = nil
        enviando += origenes.count
        let cantidad = origenes.count
        cola.async { [weak self] in
            var copiados = 0
            var ultimaFalla: String?
            for origen in origenes {
                let libre = Esclusa.nombreLibre(origen.lastPathComponent, en: destino)
                do {
                    try FileManager.default.copyItem(at: origen, to: libre)
                    Esclusa.abrirPermisos(libre)
                    copiados += 1
                } catch {
                    ultimaFalla = error.localizedDescription
                }
            }
            let hechos = copiados
            let problema = ultimaFalla
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.enviando = max(0, self.enviando - cantidad)
                self.terminarEnvio(copiados: hechos, falla: problema)
            }
        }
    }

    private func terminarEnvio(copiados: Int, falla problema: String?) {
        if let problema = problema {
            falla = a.t("No pude copiar todo a la esclusa: ", "Couldn't copy everything to the airlock: ") + problema
        }
        if copiados > 0 {
            let ruta = CarpetaWindows.unidad + "\\Esclusa"
            let texto = carpetaPropia() != nil
                ? (copiados == 1
                   ? a.t("1 archivo enviado. En Windows está en \(ruta).", "1 item sent. In Windows it's in \(ruta).")
                   : a.t("\(copiados) archivos enviados. En Windows están en \(ruta).", "\(copiados) items sent. In Windows they're in \(ruta)."))
                : (copiados == 1
                   ? a.t("1 archivo enviado. En Linux está en la carpeta Esclusa.", "1 item sent. In Linux it's in the Esclusa folder.")
                   : a.t("\(copiados) archivos enviados. En Linux están en la carpeta Esclusa.",
                         "\(copiados) items sent. In Linux they're in the Esclusa folder."))
            aviso = texto
            Sonidos.reproducir(.palanca)
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self] in
                if self?.aviso == texto {
                    self?.aviso = nil
                }
            }
        }
        recargar()
    }

    /// «foto.png», «foto 2.png», «foto 3.png»…: el primer nombre que todavía no existe.
    private static func nombreLibre(_ nombre: String, en carpeta: URL) -> URL {
        let fm = FileManager.default
        var candidato = carpeta.appendingPathComponent(nombre)
        guard fm.fileExists(atPath: candidato.path) else { return candidato }
        let completo = nombre as NSString
        let base = completo.deletingPathExtension
        let tipo = completo.pathExtension
        var numero = 2
        while fm.fileExists(atPath: candidato.path) {
            let nuevo = tipo.isEmpty ? "\(base) \(numero)" : "\(base) \(numero).\(tipo)"
            candidato = carpeta.appendingPathComponent(nuevo)
            numero += 1
        }
        return candidato
    }

    /// Deja lo copiado legible y modificable desde Linux, que entra con otro número de usuario.
    private static func abrirPermisos(_ url: URL) {
        let fm = FileManager.default
        func abrir(_ ruta: String) {
            guard let atributos = try? fm.attributesOfItem(atPath: ruta),
                  let tipo = atributos[.type] as? FileAttributeType,
                  let permisos = atributos[.posixPermissions] as? NSNumber else { return }
            if tipo == .typeDirectory {
                try? fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: ruta)
            } else if tipo == .typeRegular {
                try? fm.setAttributes([.posixPermissions: permisos.intValue | 0o666], ofItemAtPath: ruta)
            }
        }
        abrir(url.path)
        guard let recorrido = fm.enumerator(atPath: url.path) else { return }
        for caso in recorrido {
            if let relativo = caso as? String {
                abrir(url.appendingPathComponent(relativo).path)
            }
        }
    }

    // MARK: - Ordenar la esclusa

    /// Manda a la Papelera todo lo que hay en la esclusa.
    func vaciar() {
        let pendientes = cargas
        cola.async { [weak self] in
            var fallas = 0
            for carga in pendientes {
                do {
                    try FileManager.default.trashItem(at: carga.url, resultingItemURL: nil)
                } catch {
                    fallas += 1
                }
            }
            let quedaron = fallas
            DispatchQueue.main.async {
                guard let self = self else { return }
                if quedaron > 0 {
                    self.falla = self.a.t("No pude mandar \(quedaron) a la Papelera.", "Couldn't move \(quedaron) to the Trash.")
                }
                self.recargar()
            }
        }
    }

    func quitar(_ carga: Carga) {
        do {
            try FileManager.default.trashItem(at: carga.url, resultingItemURL: nil)
        } catch {
            falla = error.localizedDescription
        }
        recargar()
    }

    func abrirCarpeta() {
        if let carpeta = prepararCarpeta() {
            NSWorkspace.shared.open(carpeta)
        }
    }

    func mostrarEnFinder(_ carga: Carga) {
        NSWorkspace.shared.activateFileViewerSelecting([carga.url])
    }
}

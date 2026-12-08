import AppKit
import Foundation

/// El disco de controladores virtio-win (de Fedora) para las cápsulas de Windows. Con ellos Windows puede cambiar de
/// resolución y reconoce las demás piezas virtio. Se descarga una sola vez la versión que fija la compilación (su
/// dirección, tamaño y huella SHA-256 van en Info.plist), se revisa y se conecta como un segundo CD.
final class ControladoresWindows: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let compartido = ControladoresWindows()

    struct Info {
        let url: URL
        let sha256: String
        let tamano: Int64
        let version: String
    }

    /// Lo que la compilación de GitHub anotó en Info.plist.
    static let info: Info? = {
        guard let datos = Bundle.main.object(forInfoDictionaryKey: "AndromedaVirtioWin") as? [String: Any],
              let texto = datos["url"] as? String, let url = URL(string: texto),
              let sha256 = datos["sha256"] as? String,
              let version = datos["version"] as? String else { return nil }
        let tamano = (datos["tamano"] as? NSNumber)?.int64Value ?? 0
        return Info(url: url, sha256: sha256.lowercased(), tamano: tamano, version: version)
    }()

    @Published private(set) var estado: MotorQEMU.EstadoPaquete = .noDisponible

    private var sesion: URLSession?
    private var tarea: URLSessionDownloadTask?

    override init() {
        super.init()
        revisar()
    }

    static func archivo(_ info: Info) -> URL {
        MotorQEMU.carpetaMotores.appendingPathComponent("virtio-win-\(info.version).iso")
    }

    /// El disco ya descargado y revisado, si está en esta Mac.
    var iso: URL? {
        guard let info = ControladoresWindows.info else { return nil }
        let archivo = ControladoresWindows.archivo(info)
        return FileManager.default.fileExists(atPath: archivo.path) ? archivo : nil
    }

    func revisar() {
        if iso != nil {
            estado = .listo
        } else if ControladoresWindows.info == nil || !MotorQEMU.existeEnEstaMac {
            estado = .noDisponible
        } else {
            estado = .faltaDescargar
        }
    }

    /// Lo que pesa la descarga, para decirlo antes de empezar.
    var textoTamano: String {
        guard let tamano = ControladoresWindows.info?.tamano, tamano > 0 else { return "" }
        return Formato.bytes(tamano)
    }

    // MARK: - Descargar

    func descargar() {
        guard let info = ControladoresWindows.info else { return }
        switch estado {
        case .descargando, .instalando, .listo:
            return
        default:
            break
        }
        do {
            try FileManager.default.createDirectory(at: MotorQEMU.carpetaMotores, withIntermediateDirectories: true)
        } catch {
            estado = .falla(error.localizedDescription)
            return
        }
        estado = .descargando(0)
        let configuracion = URLSessionConfiguration.ephemeral
        configuracion.timeoutIntervalForRequest = 60
        configuracion.timeoutIntervalForResource = 6 * 3600
        let sesion = URLSession(configuration: configuracion, delegate: self, delegateQueue: nil)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        var peticion = URLRequest(url: info.url)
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
        revisar()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : (ControladoresWindows.info?.tamano ?? 0)
        guard total > 0 else { return }
        let fraccion = min(1, Double(totalBytesWritten) / Double(total))
        DispatchQueue.main.async {
            if case .descargando = self.estado {
                self.estado = .descargando(fraccion)
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let a = Ajustes.compartidos
        let codigo = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard codigo == 200, let info = ControladoresWindows.info else {
            let mensaje = a.t("El servidor de Fedora respondió \(codigo) al descargar los controladores.",
                              "Fedora's server answered \(codigo) while downloading the drivers.")
            DispatchQueue.main.async { self.estado = .falla(mensaje) }
            return
        }
        // El archivo temporal se borra en cuanto esta función regresa: se mueve antes.
        let temporal = FileManager.default.temporaryDirectory.appendingPathComponent("andromeda-virtio-\(UUID().uuidString).iso")
        do {
            try FileManager.default.moveItem(at: location, to: temporal)
        } catch {
            DispatchQueue.main.async { self.estado = .falla(error.localizedDescription) }
            return
        }
        DispatchQueue.main.async { self.estado = .instalando }
        DispatchQueue.global(qos: .userInitiated).async {
            let falla = ControladoresWindows.instalar(temporal, info: info)
            try? FileManager.default.removeItem(at: temporal)
            DispatchQueue.main.async {
                if let falla {
                    self.estado = .falla(falla)
                } else {
                    self.revisar()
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
            self.estado = .falla(a.t("No pude descargar los controladores: ", "Couldn't download the drivers: ") + error.localizedDescription)
            self.sesion = nil
            self.tarea = nil
        }
    }

    /// Revisa tamaño y huella del disco descargado y lo deja en su lugar. Devuelve el problema, o nil si salió bien.
    private static func instalar(_ descargado: URL, info: Info) -> String? {
        let a = Ajustes.compartidos
        let fm = FileManager.default
        let revision = a.t("La descarga de los controladores no pasó la revisión, así que no la usé.",
                           "The driver download didn't pass the check, so I didn't use it.")
        let tamano = ((try? fm.attributesOfItem(atPath: descargado.path))?[.size] as? NSNumber)?.int64Value ?? -1
        guard info.tamano <= 0 || tamano == info.tamano else { return revision }
        guard let huella = MotorQEMU.huellaSHA256(descargado), huella == info.sha256 else { return revision }
        let destino = archivo(info)
        do {
            if fm.fileExists(atPath: destino.path) {
                try fm.removeItem(at: destino)
            }
            try fm.moveItem(at: descargado, to: destino)
        } catch {
            return error.localizedDescription
        }
        // Los de versiones anteriores ya no hacen falta.
        let otros = (try? fm.contentsOfDirectory(at: MotorQEMU.carpetaMotores, includingPropertiesForKeys: nil)) ?? []
        for otro in otros where otro.lastPathComponent.hasPrefix("virtio-win-") && otro.lastPathComponent != destino.lastPathComponent {
            try? fm.removeItem(at: otro)
        }
        return nil
    }

    /// Solo para la prueba automática de GitHub: el disco en el estado que se quiera fotografiar.
    func simular(_ nuevo: MotorQEMU.EstadoPaquete) {
        guard ModoPrueba.activo else { return }
        estado = nuevo
    }
}

/// Qué apps muestran F1–F12 en la Touch Bar. Es el mismo ajuste que «Teclas de función» en Ajustes del Sistema →
/// Teclado → Funciones rápidas de teclado, que macOS guarda en com.apple.touchbar.agent (PresentationModePerApp).
enum BarraTactil {
    private static let dominio = "com.apple.touchbar.agent" as CFString
    private static let clave = "PresentationModePerApp" as CFString

    /// Si esta Mac tiene Touch Bar: su franja de control (ControlStrip) solo corre en esas Mac.
    static let existe: Bool = NSWorkspace.shared.runningApplications.contains {
        $0.bundleIdentifier == "com.apple.controlstrip"
    }

    static func conTeclasDeFuncion(_ app: String) -> Bool {
        let porApp = CFPreferencesCopyAppValue(clave, dominio) as? [String: Any]
        return (porApp?[app] as? String) == "functionKeys"
    }

    static func ponerTeclasDeFuncion(_ app: String, _ encendidas: Bool) {
        var porApp = (CFPreferencesCopyAppValue(clave, dominio) as? [String: Any]) ?? [:]
        if encendidas {
            porApp[app] = "functionKeys"
        } else {
            porApp.removeValue(forKey: app)
        }
        CFPreferencesSetAppValue(clave, porApp as CFDictionary, dominio)
        CFPreferencesAppSynchronize(dominio)
        // El agente de la Touch Bar lee el ajuste al arrancar; macOS lo vuelve a abrir solo.
        for proceso in ["Touch Bar agent", "ControlStrip"] {
            _ = MotorQEMU.ejecutar("/usr/bin/killall", [proceso])
        }
    }
}

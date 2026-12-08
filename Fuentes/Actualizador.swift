import Foundation
import AppKit
import CryptoKit

/// Busca versiones nuevas en las Releases de GitHub, las descarga, las revisa y cambia la app por la nueva
/// al cerrarla (o al pulsar Reiniciar y actualizar). Así no hay que reinstalar a mano.
final class Actualizador: ObservableObject {
    static let compartido = Actualizador()

    /// El repositorio donde GitHub publica cada versión y el archivo que trae la app.
    static let repositorio = "andrefgv97/andromeda-capsule"
    static let nombreArchivo = "Andromeda-Capsule-mac.zip"

    enum Estado: Equatable {
        case quieto
        case buscando
        case alDia
        case descargando(String)
        case lista(String)
        case error(String)
    }

    @Published private(set) var estado: Estado = .quieto
    /// Algo impidió instalar la versión lista (permisos, carpeta, etc.).
    @Published private(set) var avisoInstalacion: String?
    /// La versión a la que la app se acaba de actualizar sola, para decirlo una vez.
    @Published private(set) var actualizadaA: String?

    private var appNueva: URL?
    private var instalacionLanzada = false
    private var temporizador: Timer?
    private let cola = DispatchQueue(label: "com.andromedaphantom.capsule.actualizaciones")
    /// El repositorio es público: GitHub entrega las versiones sin llave ni cuenta.
    private lazy var sesion = URLSession(configuration: .ephemeral)

    private var a: Ajustes { Ajustes.compartidos }

    static var versionActual: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private static let carpeta: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return caches
            .appendingPathComponent("com.andromedaphantom.capsule", isDirectory: true)
            .appendingPathComponent("Actualizacion", isDirectory: true)
    }()

    private static var archivoResultado: URL {
        carpeta.deletingLastPathComponent().appendingPathComponent("resultado-actualizacion.txt")
    }

    /// Donde las versiones 1.2 a 1.4 guardaban una llave de GitHub, cuando el repositorio era privado.
    private static var archivoLlaveAnterior: URL {
        Rutas.raiz.deletingLastPathComponent().appendingPathComponent("llave-github.txt")
    }

    private init() {
        // El repositorio ya es público: una llave guardada antes no hace falta, así que no se deja en la Mac.
        try? FileManager.default.removeItem(at: Actualizador.archivoLlaveAnterior)
    }

    var versionLista: String? {
        if case .lista(let version) = estado { return version }
        return nil
    }

    var ocupado: Bool {
        switch estado {
        case .buscando, .descargando: return true
        default: return false
        }
    }

    func textoEstado(_ a: Ajustes) -> String {
        let actual = Actualizador.versionActual
        switch estado {
        case .quieto:
            if let nueva = actualizadaA {
                return a.t("Se actualizó sola a la versión \(nueva).", "It updated itself to version \(nueva).")
            }
            return a.t("Versión \(actual)", "Version \(actual)")
        case .buscando:
            return a.t("Buscando versiones nuevas…", "Checking for new versions…")
        case .alDia:
            return a.t("Versión \(actual) · al día", "Version \(actual) · up to date")
        case .descargando(let version):
            return a.t("Descargando la versión \(version)…", "Downloading version \(version)…")
        case .lista(let version):
            return a.t("La versión \(version) está lista.", "Version \(version) is ready.")
        case .error(let mensaje):
            return mensaje
        }
    }

    // MARK: - Arranque y búsqueda

    /// Al abrir la app: revisa cómo salió la última actualización y busca versiones nuevas si está activado.
    func arrancar() {
        revisarResultadoAnterior()
        recuperarDescargaPrevia()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            self?.buscarSiToca()
        }
        temporizador = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            self?.buscarSiToca()
        }
    }

    private func buscarSiToca() {
        guard a.actualizarSola, versionLista == nil else { return }
        buscar(manual: false)
    }

    /// Pregunta a GitHub por la última versión publicada. Si es más nueva, la descarga.
    func buscar(manual: Bool) {
        guard !ocupado else { return }
        if let version = versionLista {
            if manual {
                avisar(a.t("La versión \(version) ya está lista: se instala al cerrar la app o con Reiniciar y actualizar.",
                           "Version \(version) is ready: it installs when you quit the app or with Restart and update."))
            }
            return
        }
        guard let url = URL(string: "https://api.github.com/repos/\(Actualizador.repositorio)/releases/latest") else { return }
        estado = .buscando
        var peticion = URLRequest(url: url)
        configurar(&peticion, aceptar: "application/vnd.github+json")
        peticion.timeoutInterval = 30
        sesion.dataTask(with: peticion) { [weak self] datos, respuesta, error in
            let codigo = (respuesta as? HTTPURLResponse)?.statusCode ?? 0
            DispatchQueue.main.async {
                self?.recibir(datos: datos, codigo: codigo, error: error, manual: manual)
            }
        }.resume()
    }

    private func recibir(datos: Data?, codigo: Int, error: Error?, manual: Bool) {
        if let error = error {
            terminar(a.t("No pude conectarme con GitHub: ", "Couldn't reach GitHub: ") + error.localizedDescription, manual: manual)
            return
        }
        switch codigo {
        case 200:
            break
        case 401, 404:
            terminar(a.t("No encuentro las versiones en GitHub. Revisa que el repositorio andromeda-capsule siga siendo público.",
                         "Can't find the versions on GitHub. Check that the andromeda-capsule repository is still public."),
                     manual: manual)
            return
        case 403, 429:
            terminar(a.t("GitHub pidió esperar un rato antes de volver a preguntar. Lo intentaré más tarde.",
                         "GitHub asked to wait a while before asking again. I'll try again later."), manual: manual)
            return
        default:
            terminar(a.t("GitHub respondió con el código \(codigo). Lo intentaré más tarde.",
                         "GitHub answered with code \(codigo). I'll try again later."), manual: manual)
            return
        }
        let decodificador = JSONDecoder()
        decodificador.keyDecodingStrategy = .convertFromSnakeCase
        guard let datos = datos, let publicada = try? decodificador.decode(VersionPublicada.self, from: datos) else {
            terminar(a.t("No entendí la respuesta de GitHub.", "Couldn't read GitHub's answer."), manual: manual)
            return
        }
        let numero = publicada.tagName.hasPrefix("v") ? String(publicada.tagName.dropFirst()) : publicada.tagName
        guard Actualizador.esMasNueva(numero, que: Actualizador.versionActual) else {
            estado = .alDia
            if manual {
                avisar(a.t("Ya tienes la versión más nueva (\(Actualizador.versionActual)).",
                           "You already have the newest version (\(Actualizador.versionActual))."))
            }
            return
        }
        guard let archivo = publicada.assets.first(where: { $0.name == Actualizador.nombreArchivo }) else {
            terminar(a.t("La versión \(numero) no trae la app para Mac.", "Version \(numero) doesn't include the Mac app."), manual: manual)
            return
        }
        descargar(archivo, version: numero, manual: manual)
    }

    private func descargar(_ archivo: ArchivoPublicado, version: String, manual: Bool) {
        estado = .descargando(version)
        var peticion = URLRequest(url: archivo.url)
        configurar(&peticion, aceptar: "application/octet-stream")
        peticion.timeoutInterval = 300
        let carpeta = Actualizador.carpeta
        let fallaDescarga = a.t("No pude descargar la versión \(version). Lo intentaré más tarde.",
                                "Couldn't download version \(version). I'll try again later.")
        let fallaRevision = a.t("La descarga de la versión \(version) no pasó la revisión, así que no la instalé.",
                                "The download of version \(version) didn't pass the check, so I didn't install it.")
        let digest = archivo.digest
        sesion.downloadTask(with: peticion) { [weak self] temporal, respuesta, error in
            let codigo = (respuesta as? HTTPURLResponse)?.statusCode ?? 0
            let descargada = temporal != nil && error == nil && codigo == 200
            let app: URL?
            if let temporal = temporal, descargada {
                // El archivo temporal se borra al terminar este bloque: se revisa aquí mismo.
                app = Actualizador.preparar(zip: temporal, en: carpeta, version: version, digest: digest)
            } else {
                app = nil
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let app = app {
                    self.appNueva = app
                    self.avisoInstalacion = nil
                    self.estado = .lista(version)
                } else {
                    self.terminar(descargada ? fallaRevision : fallaDescarga, manual: manual)
                }
            }
        }.resume()
    }

    private func configurar(_ peticion: inout URLRequest, aceptar: String) {
        peticion.setValue(aceptar, forHTTPHeaderField: "Accept")
        peticion.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        peticion.setValue("AndromedaCapsule/\(Actualizador.versionActual)", forHTTPHeaderField: "User-Agent")
    }

    private func terminar(_ mensaje: String, manual: Bool) {
        estado = .error(mensaje)
        if manual { avisar(mensaje) }
    }

    private func avisar(_ mensaje: String) {
        let alerta = NSAlert()
        alerta.messageText = a.t("Actualizaciones", "Updates")
        alerta.informativeText = mensaje
        alerta.addButton(withTitle: "OK")
        alerta.runModal()
    }

    // MARK: - Revisar la descarga

    /// Comprueba la huella del zip, lo descomprime y revisa la app: mismo identificador, versión esperada y firma intacta.
    private static func preparar(zip temporal: URL, en carpeta: URL, version: String, digest: String?) -> URL? {
        let fm = FileManager.default
        try? fm.removeItem(at: carpeta)
        do {
            try fm.createDirectory(at: carpeta, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        let zip = carpeta.appendingPathComponent(nombreArchivo)
        do {
            try fm.moveItem(at: temporal, to: zip)
        } catch {
            return nil
        }
        if let digest = digest, digest.hasPrefix("sha256:") {
            guard let datos = try? Data(contentsOf: zip) else { return nil }
            let calculado = SHA256.hash(data: datos).map { String(format: "%02x", $0) }.joined()
            guard calculado == digest.dropFirst("sha256:".count).lowercased() else { return nil }
        }
        let extraida = carpeta.appendingPathComponent("extraida", isDirectory: true)
        guard ejecutar("/usr/bin/ditto", ["-x", "-k", zip.path, extraida.path]) == 0,
              let app = buscarApp(en: extraida),
              info(app, "CFBundleShortVersionString") == version,
              info(app, "CFBundleIdentifier") == Bundle.main.bundleIdentifier,
              firmaValida(app) else { return nil }
        try? fm.removeItem(at: zip)
        return app
    }

    /// Si una versión ya se había descargado (por ejemplo, macOS no dejó instalarla), se ofrece otra vez.
    private func recuperarDescargaPrevia() {
        let extraida = Actualizador.carpeta.appendingPathComponent("extraida", isDirectory: true)
        guard let app = Actualizador.buscarApp(en: extraida),
              let version = Actualizador.info(app, "CFBundleShortVersionString"),
              Actualizador.esMasNueva(version, que: Actualizador.versionActual),
              Actualizador.info(app, "CFBundleIdentifier") == Bundle.main.bundleIdentifier else {
            try? FileManager.default.removeItem(at: Actualizador.carpeta)
            return
        }
        cola.async { [weak self] in
            guard Actualizador.firmaValida(app) else { return }
            DispatchQueue.main.async {
                guard let self = self, self.versionLista == nil else { return }
                self.appNueva = app
                self.estado = .lista(version)
            }
        }
    }

    private func revisarResultadoAnterior() {
        let archivo = Actualizador.archivoResultado
        guard let texto = try? String(contentsOf: archivo, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: archivo)
        if texto.hasPrefix("ok") {
            actualizadaA = Actualizador.versionActual
        } else {
            avisoInstalacion = a.t(
                "macOS no dejó cambiar la app. Abre Ajustes del Sistema → Privacidad y seguridad → Gestión de apps, activa Andromeda Capsule y vuelve a intentarlo.",
                "macOS didn't allow replacing the app. Open System Settings → Privacy & Security → App Management, turn on Andromeda Capsule and try again.")
        }
    }

    static func esMasNueva(_ una: String, que otra: String) -> Bool {
        let partesUna = una.split(separator: ".").map { Int($0) ?? 0 }
        let partesOtra = otra.split(separator: ".").map { Int($0) ?? 0 }
        for indice in 0..<max(partesUna.count, partesOtra.count) {
            let x = indice < partesUna.count ? partesUna[indice] : 0
            let y = indice < partesOtra.count ? partesOtra[indice] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func buscarApp(en carpeta: URL) -> URL? {
        let contenido = (try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? []
        return contenido.first { $0.pathExtension == "app" }
    }

    /// Lee el Info.plist directamente: Bundle guarda en memoria los que ya abrió y podría dar uno viejo.
    private static func info(_ app: URL, _ clave: String) -> String? {
        guard let datos = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let lista = try? PropertyListSerialization.propertyList(from: datos, options: [], format: nil) as? [String: Any] else {
            return nil
        }
        return lista[clave] as? String
    }

    private static func firmaValida(_ app: URL) -> Bool {
        ejecutar("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path]) == 0
    }

    @discardableResult
    private static func ejecutar(_ programa: String, _ argumentos: [String]) -> Int32 {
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

    // MARK: - Instalar

    /// Deja listo el cambio de app: un guion espera a que la app se cierre, pone la versión nueva en su lugar
    /// y, si se pide, la vuelve a abrir. Devuelve false si no se puede instalar desde aquí.
    @discardableResult
    func instalar(relanzar: Bool) -> Bool {
        guard !instalacionLanzada, let nueva = appNueva, versionLista != nil,
              FileManager.default.fileExists(atPath: nueva.path) else { return false }
        let destino = Bundle.main.bundleURL
        if destino.path.contains("/AppTranslocation/") {
            avisoInstalacion = a.t("Mueve Andromeda Capsule a la carpeta Aplicaciones para que pueda actualizarse sola.",
                                   "Move Andromeda Capsule to the Applications folder so it can update itself.")
            return false
        }
        let carpetaApp = destino.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: carpetaApp.path) else {
            avisoInstalacion = a.t("No puedo escribir en la carpeta donde está la app. Muévela a Aplicaciones.",
                                   "I can't write to the app's folder. Move it to Applications.")
            return false
        }
        let respaldo = carpetaApp.appendingPathComponent(".\(destino.deletingPathExtension().lastPathComponent) anterior.app", isDirectory: true)
        let guion = Actualizador.carpeta.appendingPathComponent("instalar.sh")
        do {
            try Actualizador.guionInstalacion.write(to: guion, atomically: true, encoding: .utf8)
        } catch {
            avisoInstalacion = error.localizedDescription
            return false
        }
        try? FileManager.default.removeItem(at: Actualizador.archivoResultado)
        let proceso = Process()
        proceso.executableURL = URL(fileURLWithPath: "/bin/sh")
        proceso.arguments = [
            guion.path,
            String(ProcessInfo.processInfo.processIdentifier),
            nueva.path,
            destino.path,
            respaldo.path,
            relanzar ? "1" : "0",
            Actualizador.archivoResultado.path,
        ]
        proceso.standardInput = FileHandle.nullDevice
        proceso.standardOutput = FileHandle.nullDevice
        proceso.standardError = FileHandle.nullDevice
        do {
            try proceso.run()
        } catch {
            avisoInstalacion = error.localizedDescription
            return false
        }
        instalacionLanzada = true
        return true
    }

    /// Cierra la app y la vuelve a abrir ya actualizada.
    func reiniciarYActualizar() {
        guard Biblioteca.compartida.capsulasActivas.isEmpty, MotorGPU.compartido.misiones.isEmpty,
              MotorQEMU.compartido.misiones.isEmpty else {
            avisoInstalacion = a.t("Apaga o suspende las cápsulas en órbita antes de actualizar.",
                                   "Shut down or suspend the capsules in orbit before updating.")
            return
        }
        if instalar(relanzar: true) {
            NSApp.terminate(nil)
        }
    }

    /// Al cerrar la app, instala la versión que esté lista.
    func instalarAlSalir() {
        // Una cápsula con el motor GPU sigue corriendo desde dentro de esta app: se actualiza la próxima vez.
        guard a.actualizarSola, MotorGPU.compartido.misiones.isEmpty, MotorQEMU.compartido.misiones.isEmpty else { return }
        instalar(relanzar: false)
    }

    /// El guion que cambia la app. Si macOS no deja mover la app, deja la anterior en su lugar y lo anota.
    private static let guionInstalacion = """
    #!/bin/sh
    # Andromeda Capsule: cambia la app por la versión nueva en cuanto la app se cierra.
    PID="$1"
    NUEVA="$2"
    DESTINO="$3"
    RESPALDO="$4"
    RELANZAR="$5"
    RESULTADO="$6"
    i=0
    while kill -0 "$PID" 2>/dev/null; do
      sleep 0.2
      i=$((i + 1))
      if [ "$i" -gt 3000 ]; then
        exit 1
      fi
    done
    rm -rf "$RESPALDO"
    if mv "$DESTINO" "$RESPALDO"; then
      if mv "$NUEVA" "$DESTINO"; then
        echo ok > "$RESULTADO"
        rm -rf "$RESPALDO"
      else
        mv "$RESPALDO" "$DESTINO"
        echo fallo > "$RESULTADO"
      fi
    else
      echo fallo > "$RESULTADO"
    fi
    if [ "$RELANZAR" = "1" ]; then
      open "$DESTINO"
    fi

    """
}

/// Lo que importa de una versión publicada en GitHub.
private struct VersionPublicada: Decodable {
    let tagName: String
    let assets: [ArchivoPublicado]
}

private struct ArchivoPublicado: Decodable {
    let name: String
    let url: URL
    let digest: String?
}

import Foundation
import AppKit
import Virtualization
import UniformTypeIdentifiers

/// El hangar: todas las cápsulas guardadas en este Mac, sus controladores y sus instantáneas.
final class Biblioteca: ObservableObject {
    static let compartida = Biblioteca()

    @Published private(set) var capsulas: [ConfigCapsula] = []
    @Published private(set) var controles: [UUID: ControladorCapsula] = [:]
    @Published private(set) var activas: Set<UUID> = []
    @Published private(set) var instantaneas: [UUID: [Instantanea]] = [:]
    @Published var seleccion: UUID?
    @Published var mostrarNuevaCapsula = false
    @Published var capsulaEnEdicion: ConfigCapsula?
    @Published var mensajeError: String?
    @Published private(set) var trabajando: String?

    private init() {
        cargar()
    }

    var capsulasActivas: [ControladorCapsula] {
        controles.values.filter { $0.estaActiva }
    }

    var seleccionada: ConfigCapsula? {
        capsulas.first { $0.id == seleccion }
    }

    func control(_ id: UUID) -> ControladorCapsula? {
        controles[id]
    }

    private var a: Ajustes { Ajustes.compartidos }

    // MARK: - Cargar y guardar

    func cargar() {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: Rutas.raiz, withIntermediateDirectories: true)
        } catch {
            mensajeError = error.localizedDescription
        }
        let urls = (try? fm.contentsOfDirectory(at: Rutas.raiz, includingPropertiesForKeys: nil)) ?? []
        var lista: [ConfigCapsula] = []
        for url in urls where url.pathExtension == "capsula" {
            guard let datos = try? Data(contentsOf: url.appendingPathComponent("config.json")),
                  let config = try? CodificacionJSON.decodificador.decode(ConfigCapsula.self, from: datos),
                  url.lastPathComponent == "\(config.id.uuidString).capsula" else { continue }
            lista.append(config)
        }
        lista.sort { $0.creada < $1.creada }
        capsulas = lista
        for config in lista {
            if let existente = controles[config.id] {
                if !existente.estaActiva { existente.config = config }
            } else {
                registrarControl(config)
            }
            recargarInstantaneas(config.id)
        }
        if seleccion == nil || !lista.contains(where: { $0.id == seleccion }) {
            seleccion = lista.first?.id
        }
    }

    private func registrarControl(_ config: ConfigCapsula) {
        let control = ControladorCapsula(config: config)
        control.alCambiarActividad = { [weak self] id, activa in
            guard let self = self else { return }
            if activa {
                self.activas.insert(id)
            } else {
                self.activas.remove(id)
            }
        }
        controles[config.id] = control
    }

    private func escribir(_ config: ConfigCapsula) throws {
        let datos = try CodificacionJSON.codificador.encode(config)
        try datos.write(to: Rutas.config(config.id), options: .atomic)
    }

    // MARK: - Crear, cambiar y borrar

    func crear(_ borrador: ConfigCapsula) {
        var config = borrador
        config.creada = Date()
        let carpeta = Rutas.paquete(config.id)
        do {
            try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
            try crearDisco(Rutas.disco(config.id), gb: config.discoGB)
            try escribir(config)
        } catch {
            try? FileManager.default.removeItem(at: carpeta)
            mensajeError = a.t("No pude crear la cápsula: ", "Couldn't create the capsule: ") + error.localizedDescription
            return
        }
        capsulas.append(config)
        registrarControl(config)
        instantaneas[config.id] = []
        seleccion = config.id
    }

    /// El disco es un archivo disperso: ocupa espacio solo conforme Linux lo va llenando.
    private func crearDisco(_ url: URL, gb: Int) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw ErrorCapsula.mensaje(a.t("No pude crear el disco virtual.", "Couldn't create the virtual disk."))
        }
        let manejador = try FileHandle(forWritingTo: url)
        defer { try? manejador.close() }
        try manejador.truncate(atOffset: UInt64(gb) * 1_073_741_824)
    }

    func actualizar(_ config: ConfigCapsula) {
        if let control = controles[config.id], control.estaActiva {
            mensajeError = a.t("Apaga la cápsula antes de cambiar sus ajustes.", "Shut the capsule down before changing its settings.")
            return
        }
        let anterior = capsulas.first { $0.id == config.id }
        do {
            try escribir(config)
        } catch {
            mensajeError = error.localizedDescription
            return
        }
        if let anterior = anterior, !anterior.mismoHardware(que: config) {
            // Con otro hardware virtual, la memoria suspendida ya no se puede restaurar.
            try? FileManager.default.removeItem(at: Rutas.estado(config.id))
        }
        if let indice = capsulas.firstIndex(where: { $0.id == config.id }) {
            capsulas[indice] = config
        }
        controles[config.id]?.config = config
    }

    func eliminar(_ id: UUID) {
        if let control = controles[id], control.estaActiva { return }
        do {
            try FileManager.default.trashItem(at: Rutas.paquete(id), resultingItemURL: nil)
        } catch {
            mensajeError = error.localizedDescription
            return
        }
        capsulas.removeAll { $0.id == id }
        controles[id] = nil
        instantaneas[id] = nil
        activas.remove(id)
        if seleccion == id {
            seleccion = capsulas.first?.id
        }
    }

    func descartarEstado(_ id: UUID) {
        try? FileManager.default.removeItem(at: Rutas.estado(id))
        objectWillChange.send()
        controles[id]?.objectWillChange.send()
    }

    func mostrarEnFinder(_ id: UUID) {
        NSWorkspace.shared.activateFileViewerSelecting([Rutas.paquete(id)])
    }

    // MARK: - Instantáneas

    func recargarInstantaneas(_ id: UUID) {
        let carpeta = Rutas.instantaneas(id)
        let urls = (try? FileManager.default.contentsOfDirectory(at: carpeta, includingPropertiesForKeys: nil)) ?? []
        var lista: [Instantanea] = []
        for url in urls {
            if let datos = try? Data(contentsOf: url.appendingPathComponent("info.json")),
               let info = try? CodificacionJSON.decodificador.decode(Instantanea.self, from: datos) {
                lista.append(info)
            }
        }
        instantaneas[id] = lista.sorted { $0.fecha > $1.fecha }
    }

    func tomarInstantanea(_ id: UUID, nombre: String) {
        guard puedeOperarEnTierra(id) else { return }
        let info = Instantanea(id: UUID(), nombre: nombre, fecha: Date())
        let destino = Rutas.instantaneas(id).appendingPathComponent(info.id.uuidString, isDirectory: true)
        enSegundoPlano(a.t("Tomando instantánea…", "Taking snapshot…")) {
            try FileManager.default.createDirectory(at: destino, withIntermediateDirectories: true)
            try Biblioteca.copiar(Rutas.disco(id), a: destino.appendingPathComponent("disco.img"))
            if FileManager.default.fileExists(atPath: Rutas.nvram(id).path) {
                try Biblioteca.copiar(Rutas.nvram(id), a: destino.appendingPathComponent("nvram.bin"))
            }
            let datos = try CodificacionJSON.codificador.encode(info)
            try datos.write(to: destino.appendingPathComponent("info.json"), options: .atomic)
        } alTerminar: { [weak self] in
            self?.recargarInstantaneas(id)
        }
    }

    func restaurarInstantanea(_ id: UUID, _ instantanea: Instantanea) {
        guard puedeOperarEnTierra(id) else { return }
        let origen = Rutas.instantaneas(id).appendingPathComponent(instantanea.id.uuidString, isDirectory: true)
        enSegundoPlano(a.t("Volviendo a la instantánea…", "Restoring snapshot…")) {
            try Biblioteca.copiar(origen.appendingPathComponent("disco.img"), a: Rutas.disco(id))
            let nvramGuardada = origen.appendingPathComponent("nvram.bin")
            if FileManager.default.fileExists(atPath: nvramGuardada.path) {
                try Biblioteca.copiar(nvramGuardada, a: Rutas.nvram(id))
            }
            try? FileManager.default.removeItem(at: Rutas.estado(id))
        } alTerminar: { [weak self] in
            self?.controles[id]?.objectWillChange.send()
        }
    }

    func borrarInstantanea(_ id: UUID, _ instantanea: Instantanea) {
        let carpeta = Rutas.instantaneas(id).appendingPathComponent(instantanea.id.uuidString, isDirectory: true)
        do {
            try FileManager.default.removeItem(at: carpeta)
        } catch {
            mensajeError = error.localizedDescription
        }
        recargarInstantaneas(id)
    }

    // MARK: - Exportar e importar

    func exportar(_ id: UUID) {
        guard puedeOperarEnTierra(id), let config = capsulas.first(where: { $0.id == id }) else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = a.t("Exportar aquí", "Export here")
        panel.message = a.t("Elige la carpeta donde se guardará una copia de la cápsula.", "Choose the folder where a copy of the capsule will be saved.")
        guard panel.runModal() == .OK, let carpeta = panel.url else { return }
        let nombre = config.nombre.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let destino = carpeta.appendingPathComponent("\(nombre).capsula", isDirectory: true)
        let yaExiste = a.t("Ya existe \(destino.lastPathComponent) en esa carpeta.", "\(destino.lastPathComponent) already exists in that folder.")
        enSegundoPlano(a.t("Exportando cápsula…", "Exporting capsule…")) {
            if FileManager.default.fileExists(atPath: destino.path) {
                throw ErrorCapsula.mensaje(yaExiste)
            }
            try FileManager.default.copyItem(at: Rutas.paquete(id), to: destino)
        } alTerminar: {
            if FileManager.default.fileExists(atPath: destino.path) {
                NSWorkspace.shared.activateFileViewerSelecting([destino])
            }
        }
    }

    func importar() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = a.t("Importar", "Import")
        panel.message = a.t("Elige una carpeta .capsula exportada con Andromeda Capsule.", "Choose a .capsula folder exported with Andromeda Capsule.")
        guard panel.runModal() == .OK, let origen = panel.url else { return }
        guard let datos = try? Data(contentsOf: origen.appendingPathComponent("config.json")),
              var config = try? CodificacionJSON.decodificador.decode(ConfigCapsula.self, from: datos) else {
            mensajeError = a.t("Esa carpeta no es una cápsula: le falta config.json.", "That folder isn't a capsule: config.json is missing.")
            return
        }
        if capsulas.contains(where: { $0.id == config.id }) {
            config.id = UUID()
            config.direccionMAC = VZMACAddress.randomLocallyAdministered().string
            config.identificadorMaquina = VZGenericMachineIdentifier().dataRepresentation
            config.nombre += a.t(" (copia)", " (copy)")
        }
        let importada = config
        let destino = Rutas.paquete(importada.id)
        enSegundoPlano(a.t("Importando cápsula…", "Importing capsule…")) {
            try FileManager.default.copyItem(at: origen, to: destino)
            let nuevos = try CodificacionJSON.codificador.encode(importada)
            try nuevos.write(to: destino.appendingPathComponent("config.json"), options: .atomic)
            // Una memoria suspendida en otro Mac no se puede restaurar aquí.
            try? FileManager.default.removeItem(at: destino.appendingPathComponent("estado.vzvmsave"))
        } alTerminar: { [weak self] in
            self?.cargar()
            self?.seleccion = importada.id
        }
    }

    // MARK: - Ayudantes

    private func puedeOperarEnTierra(_ id: UUID) -> Bool {
        if let control = controles[id], control.estaActiva {
            mensajeError = a.t("Apaga la cápsula primero.", "Shut the capsule down first.")
            return false
        }
        return trabajando == nil
    }

    /// En APFS, copyItem hace un clon: la copia es instantánea y no ocupa espacio extra hasta que algo cambia.
    static func copiar(_ origen: URL, a destino: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destino.path) {
            try fm.removeItem(at: destino)
        }
        try fm.copyItem(at: origen, to: destino)
    }

    private func enSegundoPlano(_ mensaje: String, _ trabajo: @escaping () throws -> Void, alTerminar: @escaping () -> Void) {
        trabajando = mensaje
        DispatchQueue.global(qos: .userInitiated).async {
            var falla: Error?
            do {
                try trabajo()
            } catch {
                falla = error
            }
            DispatchQueue.main.async {
                self.trabajando = nil
                if let falla = falla {
                    self.mensajeError = falla.localizedDescription
                }
                alTerminar()
            }
        }
    }
}

/// Paneles para elegir archivos y carpetas.
enum Elegir {
    static func iso(_ a: Ajustes) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var tipos: [UTType] = [.diskImage]
        if let iso = UTType(filenameExtension: "iso") { tipos.append(iso) }
        if let img = UTType(filenameExtension: "img") { tipos.append(img) }
        panel.allowedContentTypes = tipos
        panel.prompt = a.t("Usar esta ISO", "Use this ISO")
        panel.message = a.t("Elige la imagen ISO del sistema que vas a instalar.", "Choose the ISO image of the system you're going to install.")
        guard panel.runModal() == .OK else { return nil }
        return panel.url?.path
    }

    static func carpeta(_ a: Ajustes) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = a.t("Compartir esta carpeta", "Share this folder")
        panel.message = a.t("Linux verá esta carpeta de tu Mac.", "Linux will see this folder from your Mac.")
        guard panel.runModal() == .OK else { return nil }
        return panel.url?.path
    }
}

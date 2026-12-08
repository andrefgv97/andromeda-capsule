import Foundation
import AppKit
import Virtualization
import UniformTypeIdentifiers

/// El hangar: todas las cápsulas (en este Mac o en otros discos), sus controladores y sus instantáneas.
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

    private var observadoresDiscos: [NSObjectProtocol] = []

    private init() {
        cargar()
        vigilarDiscos()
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

    /// La cápsula vive en un disco que ahora no está conectado.
    func estaDesconectada(_ id: UUID) -> Bool {
        controles[id]?.desconectada ?? false
    }

    /// Dónde se guarda una cápsula, para mostrarlo.
    func descripcionLugar(_ id: UUID, _ a: Ajustes) -> String {
        guard let paquete = Rutas.externo(id) else {
            return a.t("En esta Mac", "On this Mac")
        }
        let disco = Discos.nombre(de: paquete)
        return a.t("En «\(disco)»", "On “\(disco)”")
    }

    private func textoDesconectada(_ id: UUID) -> String {
        let disco = Discos.nombre(de: Rutas.paquete(id))
        return a.t("Conecta el disco «\(disco)» para usar esta cápsula.", "Connect the “\(disco)” disk to use this capsule.")
    }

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
        var sinDisco: Set<UUID> = []
        for url in urls where url.pathExtension == "capsula" {
            guard let config = Discos.leerConfig(en: url),
                  url.lastPathComponent == "\(config.id.uuidString).capsula" else { continue }
            lista.append(config)
        }
        // Las cápsulas guardadas en otros discos se encuentran por su enlace.
        for url in urls where url.pathExtension == "enlace" {
            guard let datos = try? Data(contentsOf: url),
                  var enlace = try? CodificacionJSON.decodificador.decode(EnlaceCapsula.self, from: datos),
                  url.deletingPathExtension().lastPathComponent == enlace.config.id.uuidString,
                  !lista.contains(where: { $0.id == enlace.config.id }) else { continue }
            let id = enlace.config.id
            if let paquete = Discos.resolver(enlace), let config = Discos.leerConfig(en: paquete), config.id == id {
                Rutas.fijarExterno(id, paquete)
                if paquete.path != enlace.ruta || config != enlace.config {
                    // El disco cambió de nombre o la configuración cambió: el enlace se pone al día.
                    enlace.ruta = paquete.path
                    enlace.marcador = Discos.marcador(de: paquete) ?? enlace.marcador
                    enlace.config = config
                    try? Discos.escribirEnlace(enlace)
                }
                lista.append(config)
            } else {
                Rutas.fijarExterno(id, URL(fileURLWithPath: enlace.ruta, isDirectory: true))
                sinDisco.insert(id)
                lista.append(enlace.config)
            }
        }
        lista.sort { $0.creada < $1.creada }
        capsulas = lista
        for config in lista {
            if let existente = controles[config.id] {
                if !existente.estaActiva { existente.config = config }
            } else {
                registrarControl(config)
            }
            if let control = controles[config.id] {
                control.desconectada = sinDisco.contains(config.id)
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

    /// Escribe la configuración de la cápsula y, si vive en otro disco, pone al día su enlace.
    static func escribir(_ config: ConfigCapsula) throws {
        let datos = try CodificacionJSON.codificador.encode(config)
        try datos.write(to: Rutas.config(config.id), options: .atomic)
        if let paquete = Rutas.externo(config.id) {
            try Discos.escribirEnlace(EnlaceCapsula(ruta: paquete.path, marcador: Discos.marcador(de: paquete), config: config))
        }
    }

    // MARK: - Crear, cambiar y borrar

    /// Crea la cápsula en la carpeta de la app o, si se elige `destino`, en esa carpeta (por ejemplo, un disco externo).
    func crear(_ borrador: ConfigCapsula, en destino: URL? = nil) {
        guard trabajando == nil else {
            mensajeError = a.t("Espera a que termine lo que está en curso.", "Wait for the current task to finish.")
            return
        }
        var config = borrador
        config.creada = Date()
        let id = config.id
        if let destino = destino {
            if let error = RevisionDestino(carpeta: destino, gb: config.discoGB, externo: true, a: a).error {
                mensajeError = error
                return
            }
        }
        let paquete = destino.map { Discos.paqueteLibre(para: config.nombre, en: $0) } ?? Rutas.interno(id)
        if destino != nil {
            Rutas.fijarExterno(id, paquete)
        }
        let creada = config
        let fallaDisco = a.t("No pude crear el disco virtual.", "Couldn't create the virtual disk.")
        let prefijo = a.t("No pude crear la cápsula: ", "Couldn't create the capsule: ")
        enSegundoPlano(a.t("Preparando la cápsula…", "Preparing the capsule…")) {
            do {
                try FileManager.default.createDirectory(at: paquete, withIntermediateDirectories: true)
                try Biblioteca.crearDisco(Rutas.disco(id), gb: creada.discoGB, falla: fallaDisco)
                try Biblioteca.escribir(creada)
            } catch {
                try? FileManager.default.removeItem(at: paquete)
                try? FileManager.default.removeItem(at: Rutas.enlace(id))
                throw ErrorCapsula.mensaje(prefijo + error.localizedDescription)
            }
        } alTerminar: { [weak self] in
            guard let self = self else { return }
            guard FileManager.default.fileExists(atPath: Rutas.config(id).path) else {
                Rutas.fijarExterno(id, nil)
                return
            }
            self.capsulas.append(creada)
            self.registrarControl(creada)
            self.instantaneas[id] = []
            self.seleccion = id
        }
    }

    /// El disco es un archivo disperso: en APFS ocupa espacio solo conforme Linux lo va llenando.
    private static func crearDisco(_ url: URL, gb: Int, falla: String) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw ErrorCapsula.mensaje(falla)
        }
        let manejador = try FileHandle(forWritingTo: url)
        defer { try? manejador.close() }
        try manejador.truncate(atOffset: UInt64(gb) * 1_073_741_824)
    }

    func actualizar(_ config: ConfigCapsula) {
        if let control = controles[config.id], control.ocupada {
            mensajeError = a.t("Apaga la cápsula antes de cambiar sus ajustes.", "Shut the capsule down before changing its settings.")
            return
        }
        if estaDesconectada(config.id) {
            mensajeError = textoDesconectada(config.id)
            return
        }
        let anterior = capsulas.first { $0.id == config.id }
        do {
            try Biblioteca.escribir(config)
        } catch {
            mensajeError = error.localizedDescription
            return
        }
        if let anterior = anterior, !anterior.mismoHardware(que: config) {
            // Con otro hardware virtual, la memoria suspendida ya no se puede restaurar (ni la de Windows).
            try? FileManager.default.removeItem(at: Rutas.estado(config.id))
            try? FileManager.default.removeItem(at: Rutas.estadoQEMU(config.id))
            try? FileManager.default.removeItem(at: Rutas.estadoQEMUInfo(config.id))
        }
        if let indice = capsulas.firstIndex(where: { $0.id == config.id }) {
            capsulas[indice] = config
        }
        controles[config.id]?.config = config
    }

    /// Manda la cápsula a la Papelera. Si su disco no está conectado, solo la quita de la lista.
    func eliminar(_ id: UUID) {
        if let control = controles[id], control.ocupada {
            mensajeError = a.t("Apaga la cápsula antes de mandarla a la Papelera.", "Shut the capsule down before moving it to the Trash.")
            return
        }
        let externa = Rutas.externo(id) != nil
        if !estaDesconectada(id) {
            do {
                try FileManager.default.trashItem(at: Rutas.paquete(id), resultingItemURL: nil)
            } catch {
                mensajeError = error.localizedDescription
                return
            }
        }
        if externa {
            try? FileManager.default.removeItem(at: Rutas.enlace(id))
            Rutas.fijarExterno(id, nil)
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
        try? FileManager.default.removeItem(at: Rutas.estadoQEMU(id))
        try? FileManager.default.removeItem(at: Rutas.estadoQEMUInfo(id))
        objectWillChange.send()
        controles[id]?.objectWillChange.send()
    }

    func mostrarEnFinder(_ id: UUID) {
        NSWorkspace.shared.activateFileViewerSelecting([Rutas.paquete(id)])
    }

    // MARK: - Duplicar

    /// Duplica una cápsula apagada junto a la original (en esta Mac o en el mismo disco): disco, firmware y TPM, con
    /// una identidad nueva (id, dirección de red e identificador de máquina). En APFS la copia es un clon: instantánea
    /// y sin espacio extra hasta que algo cambia. Las instantáneas y la memoria suspendida no se copian.
    func duplicar(_ id: UUID) {
        guard puedeOperarEnTierra(id), let original = capsulas.first(where: { $0.id == id }) else { return }
        if controles[id]?.tieneEstadoGuardado == true {
            mensajeError = a.t("Continúa la misión suspendida y apágala, o descarta su estado, antes de duplicarla.",
                               "Continue the suspended mission and shut it down, or discard its state, before duplicating it.")
            return
        }
        var copia = Biblioteca.nuevaIdentidad(original, a)
        copia.creada = Date()
        let nuevo = copia.id
        let origen = Rutas.paquete(id)
        let externo = Rutas.externo(id)
        let carpeta = externo?.deletingLastPathComponent() ?? Rutas.raiz
        if let falta = Biblioteca.faltaEspacioParaCopiar(Rutas.disco(id), en: carpeta, a) {
            mensajeError = falta
            return
        }
        let paquete = externo != nil ? Discos.paqueteLibre(para: copia.nombre, en: carpeta) : Rutas.interno(nuevo)
        if externo != nil {
            Rutas.fijarExterno(nuevo, paquete)
        }
        let duplicada = copia
        let prefijo = a.t("No pude duplicar la cápsula: ", "Couldn't duplicate the capsule: ")
        enSegundoPlano(a.t("Duplicando cápsula…", "Duplicating capsule…")) {
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: paquete, withIntermediateDirectories: true)
                // El disco, la NVRAM de Linux y las variables UEFI y el TPM de Windows: lo que necesita para arrancar igual.
                for nombre in ["disco.img", "nvram.bin", "efi-vars.fd", "tpm"] {
                    let archivo = origen.appendingPathComponent(nombre)
                    if fm.fileExists(atPath: archivo.path) {
                        try fm.copyItem(at: archivo, to: paquete.appendingPathComponent(nombre))
                    }
                }
                try Biblioteca.escribir(duplicada)
            } catch {
                try? fm.removeItem(at: paquete)
                try? fm.removeItem(at: Rutas.enlace(nuevo))
                throw ErrorCapsula.mensaje(prefijo + error.localizedDescription)
            }
        } alTerminar: { [weak self] in
            guard let self = self else { return }
            guard FileManager.default.fileExists(atPath: Rutas.config(nuevo).path) else {
                Rutas.fijarExterno(nuevo, nil)
                return
            }
            self.capsulas.append(duplicada)
            self.registrarControl(duplicada)
            self.instantaneas[nuevo] = []
            self.seleccion = nuevo
        }
    }

    /// Si copiar el disco a esa carpeta no puede ser un clon (otro volumen, o uno que no es APFS) y no cabe, dice por qué.
    private static func faltaEspacioParaCopiar(_ disco: URL, en carpeta: URL, _ a: Ajustes) -> String? {
        let claves: Set<URLResourceKey> = [.volumeIdentifierKey, .volumeSupportsFileCloningKey,
                                           .volumeAvailableCapacityForImportantUsageKey]
        guard let destino = try? carpeta.resourceValues(forKeys: claves),
              let fuente = try? disco.resourceValues(forKeys: [.volumeIdentifierKey, .totalFileAllocatedSizeKey]) else {
            return nil
        }
        let mismoVolumen = (destino.volumeIdentifier as? NSObject)?.isEqual(fuente.volumeIdentifier) ?? false
        if mismoVolumen && destino.volumeSupportsFileCloning == true { return nil }
        let necesita = Int64(fuente.totalFileAllocatedSize ?? 0) + 512 * 1_048_576
        guard let libres = destino.volumeAvailableCapacityForImportantUsage, libres < necesita else { return nil }
        return a.t("No cabe la copia: hacen falta \(Formato.bytes(necesita)) y quedan \(Formato.bytes(libres)).",
                   "The copy doesn't fit: it needs \(Formato.bytes(necesita)) and \(Formato.bytes(libres)) are left.")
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
            // Windows (QEMU): sus variables UEFI y su TPM van con el disco; sin ellos, BitLocker o Windows Hello
            // podrían no reconocer la máquina al volver.
            if FileManager.default.fileExists(atPath: Rutas.variablesUEFI(id).path) {
                try Biblioteca.copiar(Rutas.variablesUEFI(id), a: destino.appendingPathComponent("efi-vars.fd"))
            }
            if FileManager.default.fileExists(atPath: Rutas.tpm(id).path) {
                try Biblioteca.copiar(Rutas.tpm(id), a: destino.appendingPathComponent("tpm", isDirectory: true))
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
            let variablesGuardadas = origen.appendingPathComponent("efi-vars.fd")
            if FileManager.default.fileExists(atPath: variablesGuardadas.path) {
                try Biblioteca.copiar(variablesGuardadas, a: Rutas.variablesUEFI(id))
            }
            let tpmGuardado = origen.appendingPathComponent("tpm", isDirectory: true)
            if FileManager.default.fileExists(atPath: tpmGuardado.path) {
                try Biblioteca.copiar(tpmGuardado, a: Rutas.tpm(id))
            }
            // La memoria suspendida corresponde al disco de antes: con otro disco ya no sirve.
            try? FileManager.default.removeItem(at: Rutas.estado(id))
            try? FileManager.default.removeItem(at: Rutas.estadoQEMU(id))
            try? FileManager.default.removeItem(at: Rutas.estadoQEMUInfo(id))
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
        let destino = carpeta.appendingPathComponent("\(Discos.nombreDeArchivo(config.nombre)).capsula", isDirectory: true)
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
        guard let config = Discos.leerConfig(en: origen) else {
            mensajeError = a.t("Esa carpeta no es una cápsula: le falta config.json.", "That folder isn't a capsule: config.json is missing.")
            return
        }
        let rutaOrigen = origen.standardizedFileURL.path
        if let existente = capsulas.first(where: { Rutas.paquete($0.id).standardizedFileURL.path == rutaOrigen }) {
            seleccion = existente.id
            mensajeError = a.t("Esa cápsula ya está en tu lista.", "That capsule is already on your list.")
            return
        }
        if estaDesconectada(config.id) {
            // Es una cápsula de la lista cuyo disco no se encontraba (o que se movió): se vuelve a enlazar.
            enlazar(origen, config)
            return
        }
        let alerta = NSAlert()
        alerta.messageText = a.t("¿Cómo agrego «\(config.nombre)»?", "How should I add “\(config.nombre)”?")
        alerta.informativeText = a.t(
            "Puedes usarla desde donde está, por ejemplo desde tu disco externo, o copiarla a esta Mac.",
            "You can use it where it is, for example from your external disk, or copy it to this Mac.")
        alerta.addButton(withTitle: a.t("Usarla desde ahí", "Use it from there"))
        alerta.addButton(withTitle: a.t("Copiarla a esta Mac", "Copy it to this Mac"))
        alerta.addButton(withTitle: a.t("Cancelar", "Cancel"))
        switch alerta.runModal() {
        case .alertFirstButtonReturn:
            enlazar(origen, config)
        case .alertSecondButtonReturn:
            copiarAdentro(origen, config)
        default:
            break
        }
    }

    /// Usa la cápsula desde donde está: la app solo guarda un enlace a ella.
    private func enlazar(_ origen: URL, _ original: ConfigCapsula) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: origen.appendingPathComponent("disco.img").path) else {
            mensajeError = a.t("A esa cápsula le falta su disco (disco.img).", "That capsule is missing its disk (disco.img).")
            return
        }
        guard fm.isWritableFile(atPath: origen.path) else {
            mensajeError = a.t("Esa cápsula está en un disco de solo lectura. Cópiala a esta Mac o formatea el disco como APFS.",
                               "That capsule is on a read-only disk. Copy it to this Mac or format the disk as APFS.")
            return
        }
        var config = original
        if capsulas.contains(where: { $0.id == config.id }) && !estaDesconectada(config.id) {
            // Es una copia de una cápsula que ya tienes: necesita su propia identidad.
            config = Biblioteca.nuevaIdentidad(config, a)
            do {
                let datos = try CodificacionJSON.codificador.encode(config)
                try datos.write(to: origen.appendingPathComponent("config.json"), options: .atomic)
            } catch {
                mensajeError = error.localizedDescription
                return
            }
            try? fm.removeItem(at: origen.appendingPathComponent("estado.vzvmsave"))
        }
        do {
            try Discos.escribirEnlace(EnlaceCapsula(ruta: origen.path, marcador: Discos.marcador(de: origen), config: config))
        } catch {
            mensajeError = error.localizedDescription
            return
        }
        cargar()
        seleccion = config.id
    }

    /// Copia la cápsula a la carpeta de la app.
    private func copiarAdentro(_ origen: URL, _ original: ConfigCapsula) {
        var config = original
        if capsulas.contains(where: { $0.id == config.id }) {
            config = Biblioteca.nuevaIdentidad(config, a)
        }
        let importada = config
        let destino = Rutas.interno(importada.id)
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

    /// Una copia necesita su propia identidad: id, dirección de red e identificador de máquina.
    private static func nuevaIdentidad(_ config: ConfigCapsula, _ a: Ajustes) -> ConfigCapsula {
        var nueva = config
        nueva.id = UUID()
        nueva.direccionMAC = VZMACAddress.randomLocallyAdministered().string
        nueva.identificadorMaquina = VZGenericMachineIdentifier().dataRepresentation
        nueva.nombre += a.t(" (copia)", " (copy)")
        return nueva
    }

    // MARK: - Discos que se conectan y desconectan

    private func vigilarDiscos() {
        let centro = NSWorkspace.shared.notificationCenter
        let avisos = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification]
        for nombre in avisos {
            let observador = centro.addObserver(forName: nombre, object: nil, queue: .main) { [weak self] aviso in
                self?.discoCambio(aviso)
            }
            observadoresDiscos.append(observador)
        }
    }

    private func discoCambio(_ aviso: Notification) {
        if aviso.name == NSWorkspace.didUnmountNotification,
           let volumen = aviso.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL {
            // Si una cápsula en órbita perdió su disco, se detiene: ya no puede leer ni escribir.
            let prefijo = volumen.standardizedFileURL.path
            for (id, control) in controles where control.estaActiva {
                guard let paquete = Rutas.externo(id), paquete.standardizedFileURL.path.hasPrefix(prefijo + "/") else { continue }
                control.abortar()
                control.aviso = a.t("Se desconectó el disco «\(Discos.nombre(de: paquete))» y la cápsula se detuvo.",
                                    "The “\(Discos.nombre(de: paquete))” disk was disconnected and the capsule stopped.")
            }
        }
        cargar()
    }

    // MARK: - Ayudantes

    private func puedeOperarEnTierra(_ id: UUID) -> Bool {
        if estaDesconectada(id) {
            mensajeError = textoDesconectada(id)
            return false
        }
        if let control = controles[id], control.ocupada {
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

    /// Dónde guardar una cápsula nueva: un disco externo o cualquier carpeta.
    static func destino(_ a: Ajustes) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Volumes", isDirectory: true)
        panel.prompt = a.t("Guardarla aquí", "Store it here")
        panel.message = a.t("Elige un disco externo o una carpeta. Ahí se creará la cápsula.",
                            "Choose an external disk or a folder. The capsule will be created there.")
        guard panel.runModal() == .OK else { return nil }
        return panel.url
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

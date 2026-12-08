import SwiftUI
import AppKit

/// Modo de prueba para la compilación automática. Con la variable de entorno CAPSULE_PRUEBA=<carpeta>,
/// la app recorre sola todos los temas, deja en esa carpeta una marca por cada pantalla (para que el guion
/// herramientas/prueba-temas.sh le tome una captura) y se cierra. Así GitHub comprueba que ningún tema
/// cierra la app antes de publicar una versión. Sin esa variable, nada de esto se ejecuta.
enum ModoPrueba {
    static let carpeta: URL? = {
        guard let ruta = ProcessInfo.processInfo.environment["CAPSULE_PRUEBA"], !ruta.isEmpty else { return nil }
        return URL(fileURLWithPath: ruta, isDirectory: true)
    }()

    static var activo: Bool { carpeta != nil }

    private enum Paso {
        case tema(TemaID)
        case esperar(Double)
        /// Deja la marca de una pantalla y espera a que le tomen la captura.
        case marca(String)
        case accion(() -> Void)
    }

    private static var pasos: [Paso] = []
    private static var capsulaDePrueba: UUID?
    private static var capsulaWindows: UUID?
    private static var capsulaCopia: UUID?

    static func arrancar() {
        guard let carpeta = carpeta else { return }
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        let pedidos = (ProcessInfo.processInfo.environment["CAPSULE_PRUEBA_TEMAS"] ?? "")
            .split(separator: ",")
            .compactMap { TemaID(rawValue: String($0)) }
        let temas: [TemaID] = pedidos.isEmpty ? TemaID.allCases : pedidos

        var lista: [Paso] = [
            .esperar(2.5),
            .accion { NSApp.activate() },
            .esperar(0.5),
            .marca("0-arranque"),
        ]
        // 1. Cada tema con la lista de cápsulas vacía.
        for tema in temas {
            lista += [.tema(tema), .esperar(1.6), .marca("1-\(tema.rawValue)")]
        }
        // 2. Cambios rápidos de tema, dos vueltas.
        for _ in 0..<2 {
            for tema in temas {
                lista += [.tema(tema), .esperar(0.35)]
            }
        }
        lista.append(.marca("2-cambios-rapidos"))
        // 3. Cada tema con una cápsula de prueba en la lista y un archivo de muestra en su esclusa.
        //    Dos capturas por tema, para distinguir un defecto de la app de un dibujo incompleto de la Mac de prueba.
        //    Andromeda Linux se enseña con una versión de muestra, sin preguntarle a GitHub.
        lista += [.accion { AndromedaLinux.compartido.simular(.revisado) },
                  .accion { crearCapsula() }, .esperar(2.0), .accion { llenarEsclusa() }, .esperar(1.5)]
        for tema in temas {
            lista += [.tema(tema), .esperar(1.6), .marca("3-\(tema.rawValue)"), .esperar(0.9), .marca("3-\(tema.rawValue)-b")]
        }
        // 3b. La descarga de Andromeda Linux en la lista de prevuelo: a medias y ya en la Mac.
        lista += [
            .tema(.sala), .esperar(1.0),
            .accion { AndromedaLinux.compartido.simular(.descargando(parte: 1, hecho: 2_900_000_000)) },
            .esperar(1.0),
            .marca("3-andromeda-linux-descargando"),
            .accion { AndromedaLinux.compartido.simular(.revisado, descargada: true) },
            .esperar(1.0),
            .marca("3-andromeda-linux-lista"),
            .accion { AndromedaLinux.compartido.simular(.revisado) },
            .esperar(0.4),
        ]
        // 4. El formulario de cápsula nueva.
        lista += [
            .accion { Biblioteca.compartida.mostrarNuevaCapsula = true },
            .esperar(1.8),
            .marca("4-formulario"),
            .accion { Biblioteca.compartida.mostrarNuevaCapsula = false },
            .esperar(0.8),
        ]
        // 4b. Duplicar la cápsula de prueba: la copia aparece en la lista, seleccionada.
        lista += [
            .accion { if let id = capsulaDePrueba { Biblioteca.compartida.duplicar(id) } },
            .esperar(2.0),
            .accion { anotarCopia() },
            .marca("4-duplicada"),
            .accion { Biblioteca.compartida.seleccion = capsulaDePrueba },
            .esperar(0.8),
        ]
        // 5. La barra y el letrero de la pantalla completa, a la vista sobre la consola: en la Mac de prueba no se
        //    puede encender una cápsula, así que se enseñan aparte, en un tema oscuro y en uno claro.
        lista += [
            .tema(.sala), .esperar(1.4),
            .accion { ModoPantallaCompleta.compartido.mostrarMuestra(true) },
            .esperar(1.0),
            .marca("5-pantalla-completa-sala"),
            .tema(.sakura), .esperar(1.4),
            .marca("5-pantalla-completa-sakura"),
            .accion { ModoPantallaCompleta.compartido.mostrarMuestra(false) },
            .esperar(0.4),
        ]
        // 6. El motor GPU: sus mandos y la hoja para preparar Linux (en un tema oscuro y en uno claro), y una misión
        //    de muestra para ver la consola en órbita y al abortarla. La Mac de prueba no trae el motor: se enseña
        //    en modo de muestra, y la misión es un proceso que solo espera.
        lista += [
            .tema(.nebulosa), .esperar(1.0),
            .accion { MotorGPU.compartido.muestra = true },
            .esperar(1.2),
            .marca("6-motor-gpu"),
            // La cápsula se lanza con el motor GPU: la barra ofrece el motor normal, y los ajustes enseñan «Motor».
            .accion { cambiarMotor(.gpu) },
            .esperar(1.0),
            .marca("6-motor-elegido"),
            .accion { editarCapsulaDePrueba() },
            .esperar(1.8),
            .marca("6-ajustes-motor"),
            .accion { Biblioteca.compartida.capsulaEnEdicion = nil },
            .esperar(0.8),
            .accion { cambiarMotor(.apple) },
            .esperar(0.6),
            .accion { MotorGPU.compartido.mostrarPreparacion = true },
            .esperar(1.6),
            .marca("6-preparar-linux-nebulosa"),
            .tema(.sakura), .esperar(1.4),
            .marca("6-preparar-linux-sakura"),
            .accion { MotorGPU.compartido.mostrarPreparacion = false },
            .esperar(0.8),
            .tema(.sala), .esperar(1.0),
            // En órbita con la carpeta compartida y la esclusa (con el archivo de muestra del paso 3).
            .accion { compartirCarpeta(capsulaDePrueba) },
            .esperar(0.6),
            .accion { simularMotorGPU() },
            .esperar(1.6),
            .marca("6-motor-gpu-en-orbita"),
            .esperar(1.0),
            .marca("6-motor-gpu-en-orbita-b"),
            .accion { if let id = capsulaDePrueba { MotorGPU.compartido.forzar(id) } },
            .esperar(1.6),
            .marca("6-motor-gpu-abortado"),
            .accion { MotorGPU.compartido.muestra = false },
            .esperar(0.4),
        ]
        // 7. Windows con QEMU: una cápsula de Windows con el paquete por descargar (en un tema oscuro y en uno
        //    claro), descargando y listo; sus ajustes y el formulario nuevo con la opción de sistema; una misión
        //    de muestra en órbita y al abortarla; suspendida; y la misma cápsula como Windows para ARM. La Mac de
        //    prueba (Apple Silicon) no corre QEMU: se enseña en modo de muestra, y la misión es un proceso que solo
        //    espera.
        lista += [
            .tema(.nebulosa),
            .accion { MotorQEMU.compartido.muestra = true },
            .accion { MotorQEMU.compartido.simularPaquete(.faltaDescargar) },
            .accion { ControladoresWindows.compartido.simular(.faltaDescargar) },
            .accion { crearCapsulaWindows() },
            .esperar(2.0),
            .marca("7-windows-prevuelo-nebulosa"),
            .tema(.sakura), .esperar(1.4),
            .marca("7-windows-prevuelo-sakura"),
            .accion { MotorQEMU.compartido.simularPaquete(.descargando(0.42)) },
            .accion { ControladoresWindows.compartido.simular(.descargando(0.65)) },
            .esperar(0.8),
            .marca("7-windows-descargando"),
            .tema(.sala),
            .accion { MotorQEMU.compartido.simularPaquete(.listo) },
            .accion { ControladoresWindows.compartido.simular(.listo) },
            .esperar(1.4),
            .marca("7-windows-listo"),
            // La carpeta compartida por la red: con «Compartir archivos» de macOS apagado y encendido.
            .accion { CarpetaWindows.compartida.simular(false) },
            .accion { compartirCarpeta(capsulaWindows) },
            .esperar(0.6),
            // La esclusa de Windows: la carpeta Esclusa dentro de la compartida, con un archivo de muestra.
            .accion { llenarEsclusa(capsulaWindows) },
            .esperar(1.4),
            .marca("7-windows-carpeta"),
            .accion { editarCapsulaWindows() },
            .esperar(1.8),
            .marca("7-windows-ajustes"),
            .accion { Biblioteca.compartida.capsulaEnEdicion = nil },
            .esperar(0.8),
            .accion { Biblioteca.compartida.mostrarNuevaCapsula = true },
            .esperar(1.8),
            .marca("7-formulario-con-sistema"),
            .accion { Biblioteca.compartida.mostrarNuevaCapsula = false },
            .esperar(0.8),
            .accion { simularQEMU() },
            .esperar(1.6),
            .marca("7-windows-en-orbita"),
            .esperar(1.0),
            .marca("7-windows-en-orbita-b"),
            .accion { CarpetaWindows.compartida.simular(true) },
            .esperar(1.2),
            .marca("7-windows-en-orbita-smb"),
            .accion { if let id = capsulaWindows { MotorQEMU.compartido.forzar(id) } },
            .esperar(1.6),
            .marca("7-windows-abortado"),
            // Suspendida (disco SATA): un archivo de memoria de muestra; la consola ofrece continuar o descartarla.
            .accion { simularWindowsSuspendida() },
            .esperar(1.4),
            .marca("7-windows-suspendida"),
            .accion { if let id = capsulaWindows { Biblioteca.compartida.descartarEstado(id) } },
            .esperar(0.6),
            // Windows 11 para ARM (Mac con Apple Silicon): la lista de prevuelo y los ajustes, con sus textos.
            .accion { cambiarWindowsAARM() },
            .esperar(1.4),
            .marca("7-windows-arm-prevuelo"),
            .accion { editarCapsulaWindows() },
            .esperar(1.8),
            .marca("7-windows-arm-ajustes"),
            .accion { Biblioteca.compartida.capsulaEnEdicion = nil },
            .esperar(0.8),
            .accion { MotorQEMU.compartido.muestra = false },
            .accion { CarpetaWindows.compartida.simular(nil) },
            .esperar(0.4),
        ]
        // 9. Limpieza y cierre normal.
        lista += [
            .accion { borrarCapsula() },
            .esperar(1.0),
            .marca("9-fin"),
            .accion { NSApp.terminate(nil) },
        ]
        pasos = lista
        siguiente()
    }

    private static func siguiente() {
        guard !pasos.isEmpty else { return }
        let paso = pasos.removeFirst()
        switch paso {
        case .tema(let tema):
            Ajustes.compartidos.temaID = tema
            DispatchQueue.main.async { siguiente() }
        case .esperar(let segundos):
            DispatchQueue.main.asyncAfter(deadline: .now() + segundos) { siguiente() }
        case .marca(let nombre):
            marcar(nombre)
        case .accion(let accion):
            accion()
            DispatchQueue.main.async { siguiente() }
        }
    }

    /// Escribe <nombre>.listo con el número de la ventana visible y sigue cuando aparece <nombre>.hecho.
    private static func marcar(_ nombre: String) {
        guard let carpeta = carpeta else { return }
        let listo = carpeta.appendingPathComponent("\(nombre).listo")
        let hecho = carpeta.appendingPathComponent("\(nombre).hecho")
        try? "\(ventanaVisible())".write(to: listo, atomically: true, encoding: .utf8)
        esperarCaptura(hecho, intentos: 60)
    }

    private static func esperarCaptura(_ hecho: URL, intentos: Int) {
        if intentos <= 0 || FileManager.default.fileExists(atPath: hecho.path) {
            siguiente()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            esperarCaptura(hecho, intentos: intentos - 1)
        }
    }

    /// El número de la ventana principal o, si tiene una hoja abierta (un formulario), el de la hoja.
    private static func ventanaVisible() -> Int {
        let principal = NSApp.windows.first { ventana in
            ventana.isVisible && ventana.styleMask.contains(.titled) && ventana.sheetParent == nil
        }
        if let hoja = principal?.attachedSheet {
            return hoja.windowNumber
        }
        return principal?.windowNumber ?? 0
    }

    private static func crearCapsula() {
        var config = ConfigCapsula.borrador()
        config.nombre = "Ubuntu de prueba"
        capsulaDePrueba = config.id
        Biblioteca.compartida.crear(config)
    }

    /// Deja un archivo de muestra en la esclusa de una cápsula de prueba, como si se hubiera soltado desde el Finder.
    private static func llenarEsclusa(_ cual: UUID? = nil) {
        guard let carpeta = carpeta, let id = cual ?? capsulaDePrueba, let control = Biblioteca.compartida.control(id) else { return }
        let muestra = carpeta.appendingPathComponent("Carta de navegación.txt")
        try? "Archivo de muestra de la prueba de arranque.\n".write(to: muestra, atomically: true, encoding: .utf8)
        control.esclusa.enviar([muestra])
    }

    /// Le da a una cápsula de prueba la carpeta de la prueba como carpeta compartida.
    private static func compartirCarpeta(_ id: UUID?) {
        guard let id = id, let carpeta = carpeta, let control = Biblioteca.compartida.control(id) else { return }
        var config = control.config
        config.rutaCompartida = carpeta.path
        Biblioteca.compartida.actualizar(config)
    }

    /// Deja un archivo de memoria de muestra en la cápsula de Windows, como si se hubiera suspendido.
    private static func simularWindowsSuspendida() {
        guard let id = capsulaWindows, let control = Biblioteca.compartida.control(id) else { return }
        try? Data("muestra".utf8).write(to: Rutas.estadoQEMU(id))
        control.objectWillChange.send()
        Biblioteca.compartida.objectWillChange.send()
    }

    private static func simularMotorGPU() {
        guard let id = capsulaDePrueba, let control = Biblioteca.compartida.control(id) else { return }
        MotorGPU.compartido.simular(control)
    }

    private static func crearCapsulaWindows() {
        var config = ConfigCapsula.borrador()
        config.nombre = "Windows de prueba"
        config.cambiarSistema(.windows)
        // La Mac de prueba tiene Apple Silicon: la cápsula se fija como de Intel para enseñar Suspender.
        config.arquitectura = "x86_64"
        config.interfazDisco = .sata
        config.discoGB = ConfigCapsula.discoMinimoWindowsGB
        capsulaWindows = config.id
        Biblioteca.compartida.crear(config)
    }

    /// La misma cápsula como Windows para ARM (el de las Mac con Apple Silicon), para fotografiar sus textos.
    private static func cambiarWindowsAARM() {
        guard let id = capsulaWindows, let control = Biblioteca.compartida.control(id) else { return }
        var config = control.config
        config.arquitectura = "arm64"
        config.interfazDisco = nil
        Biblioteca.compartida.actualizar(config)
    }

    /// La copia que hizo «Duplicar» queda seleccionada; se anota para borrarla al final.
    private static func anotarCopia() {
        if let id = Biblioteca.compartida.seleccion, id != capsulaDePrueba {
            capsulaCopia = id
        }
    }

    private static func cambiarMotor(_ motor: MotorCapsula) {
        guard let id = capsulaDePrueba, let control = Biblioteca.compartida.control(id) else { return }
        var config = control.config
        config.motor = motor
        Biblioteca.compartida.actualizar(config)
    }

    private static func editarCapsulaDePrueba() {
        guard let id = capsulaDePrueba, let control = Biblioteca.compartida.control(id) else { return }
        Biblioteca.compartida.capsulaEnEdicion = control.config
    }

    private static func editarCapsulaWindows() {
        guard let id = capsulaWindows, let control = Biblioteca.compartida.control(id) else { return }
        Biblioteca.compartida.capsulaEnEdicion = control.config
    }

    private static func simularQEMU() {
        guard let id = capsulaWindows, let control = Biblioteca.compartida.control(id) else { return }
        MotorQEMU.compartido.simular(control)
    }

    /// Manda las cápsulas de prueba (y la copia) a la Papelera.
    private static func borrarCapsula() {
        for id in [capsulaWindows, capsulaCopia, capsulaDePrueba].compactMap({ $0 }) {
            Biblioteca.compartida.eliminar(id)
        }
    }
}

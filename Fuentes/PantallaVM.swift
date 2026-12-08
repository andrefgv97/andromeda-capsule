import SwiftUI
import AppKit
import Virtualization

/// La pantalla de la cápsula. Haz clic dentro para escribir en Linux.
/// Si la esclusa está conectada, acepta archivos arrastrados desde el Finder y avisa para mandarlos a Linux.
struct PantallaVM: NSViewRepresentable {
    let maquina: VZVirtualMachine
    let capturarAtajos: Bool
    /// Linux cambia de resolución con el tamaño de la vista; apagado, se queda con la suya y la vista la amplía.
    var adaptarPantalla = true
    var aceptaArchivos = false
    var alSoltar: ([URL]) -> Void = { _ in }

    func makeNSView(context: Context) -> ContenedorPantalla {
        let contenedor = ContenedorPantalla(frame: .zero)
        let vista = contenedor.pantalla
        vista.virtualMachine = maquina
        vista.capturesSystemKeys = capturarAtajos
        vista.automaticallyReconfiguresDisplay = adaptarPantalla
        conectar(contenedor)
        DispatchQueue.main.async {
            contenedor.window?.makeFirstResponder(vista)
        }
        return contenedor
    }

    func updateNSView(_ contenedor: ContenedorPantalla, context: Context) {
        let vista = contenedor.pantalla
        if vista.virtualMachine !== maquina {
            vista.virtualMachine = maquina
        }
        if vista.capturesSystemKeys != capturarAtajos {
            vista.capturesSystemKeys = capturarAtajos
        }
        if vista.automaticallyReconfiguresDisplay != adaptarPantalla {
            vista.automaticallyReconfiguresDisplay = adaptarPantalla
        }
        conectar(contenedor)
    }

    private func conectar(_ contenedor: ContenedorPantalla) {
        contenedor.aceptaArchivos = aceptaArchivos
        contenedor.alSoltar = alSoltar
    }
}

/// Envuelve la pantalla de la máquina virtual para recibir los archivos que se sueltan encima.
/// Mientras hay archivos pasando por encima, muestra el aviso «Suelta para mandar a Linux».
/// En una MacBook con Touch Bar, mientras Linux tiene el foco, pone F1–F12 en la Touch Bar.
final class ContenedorPantalla: NSView, NSTouchBarDelegate {
    let pantalla = VZVirtualMachineView()
    var aceptaArchivos = false
    var alSoltar: ([URL]) -> Void = { _ in }

    /// El aviso vive dentro de este contenedor (y no encima, en SwiftUI) para que el arrastre nunca salga de él.
    private lazy var aviso: NSView = {
        let vista = NSHostingView(rootView: AvisoSoltar().environmentObject(Ajustes.compartidos))
        vista.sizingOptions = []
        vista.frame = bounds
        vista.autoresizingMask = [.width, .height]
        vista.isHidden = true
        addSubview(vista, positioned: .above, relativeTo: pantalla)
        return vista
    }()

    private func alArrastrar(_ encima: Bool) {
        aviso.isHidden = !encima
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        preparar()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        preparar()
    }

    private func preparar() {
        pantalla.frame = bounds
        pantalla.autoresizingMask = [.width, .height]
        addSubview(pantalla)
        registerForDraggedTypes([.fileURL])
    }

    /// Los archivos y carpetas que trae el arrastre.
    private func archivos(_ arrastre: NSDraggingInfo) -> [URL] {
        let opciones: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let objetos = arrastre.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: opciones) ?? []
        return objetos.compactMap { $0 as? URL }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard aceptaArchivos, !archivos(sender).isEmpty else { return [] }
        alArrastrar(true)
        return NSDragOperation.copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard aceptaArchivos, !archivos(sender).isEmpty else { return [] }
        return NSDragOperation.copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        alArrastrar(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        alArrastrar(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = archivos(sender)
        alArrastrar(false)
        guard aceptaArchivos, !urls.isEmpty else { return false }
        alSoltar(urls)
        return true
    }

    // MARK: - Touch Bar: F1–F12 para Linux

    static let teclasDeFuncion = NSTouchBarItem.Identifier("com.andromedaphantom.capsule.teclas-de-funcion")

    /// Códigos de tecla de macOS para F1–F12, en orden.
    static let codigosF: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]

    /// La pantalla de Linux es la que tiene el foco y este contenedor la sigue en la cadena de respuesta:
    /// macOS le pide aquí la Touch Bar mientras se escribe en Linux, y deja la normal en el resto de la app.
    override func makeTouchBar() -> NSTouchBar? {
        let barra = NSTouchBar()
        barra.delegate = self
        barra.defaultItemIdentifiers = [ContenedorPantalla.teclasDeFuncion]
        barra.principalItemIdentifier = ContenedorPantalla.teclasDeFuncion
        return barra
    }

    func touchBar(_ touchBar: NSTouchBar, makeItemForIdentifier identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem? {
        guard identifier == ContenedorPantalla.teclasDeFuncion else { return nil }
        let etiquetas = (1...12).map { "F\($0)" }
        let teclas = NSSegmentedControl(labels: etiquetas, trackingMode: .momentary,
                                        target: self, action: #selector(tocarTeclaDeFuncion(_:)))
        teclas.segmentStyle = .separated
        // Angostas a propósito: así caben las doce junto a la tira de control de macOS.
        for indice in etiquetas.indices {
            teclas.setWidth(40, forSegment: indice)
        }
        let elemento = NSCustomTouchBarItem(identifier: identifier)
        elemento.view = teclas
        elemento.customizationLabel = "F1–F12"
        return elemento
    }

    @objc private func tocarTeclaDeFuncion(_ teclas: NSSegmentedControl) {
        let indice = teclas.selectedSegment
        guard ContenedorPantalla.codigosF.indices.contains(indice) else { return }
        mandarTecla(codigo: ContenedorPantalla.codigosF[indice], caracter: UInt32(NSF1FunctionKey + indice))
    }

    /// Manda a Linux una tecla como si viniera del teclado de la Mac: se oprime y se suelta. Las teclas que
    /// estén apretadas en el teclado (⌥, ⌃…) siguen apretadas, así que ⌥ + F4 llega a Linux como Alt + F4.
    private func mandarTecla(codigo: UInt16, caracter: UInt32) {
        guard let ventana = window, let escalar = UnicodeScalar(caracter) else { return }
        if ventana.firstResponder !== pantalla {
            ventana.makeFirstResponder(pantalla)
        }
        let texto = String(Character(escalar))
        let modificadores = NSEvent.modifierFlags.union(.function)
        for tipo in [NSEvent.EventType.keyDown, .keyUp] {
            guard let evento = NSEvent.keyEvent(with: tipo, location: .zero, modifierFlags: modificadores,
                                                timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: ventana.windowNumber, context: nil,
                                                characters: texto, charactersIgnoringModifiers: texto,
                                                isARepeat: false, keyCode: codigo) else { continue }
            if tipo == .keyDown {
                pantalla.keyDown(with: evento)
            } else {
                pantalla.keyUp(with: evento)
            }
        }
    }
}

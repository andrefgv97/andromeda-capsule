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
final class ContenedorPantalla: NSView {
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
}

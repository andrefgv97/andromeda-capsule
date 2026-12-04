import SwiftUI
import AppKit
import Virtualization

/// La pantalla de la cápsula. Haz clic dentro para escribir en Linux.
struct PantallaVM: NSViewRepresentable {
    let maquina: VZVirtualMachine
    let capturarAtajos: Bool

    func makeNSView(context: Context) -> VZVirtualMachineView {
        let vista = VZVirtualMachineView()
        vista.virtualMachine = maquina
        vista.capturesSystemKeys = capturarAtajos
        vista.automaticallyReconfiguresDisplay = true
        DispatchQueue.main.async {
            vista.window?.makeFirstResponder(vista)
        }
        return vista
    }

    func updateNSView(_ vista: VZVirtualMachineView, context: Context) {
        if vista.virtualMachine !== maquina {
            vista.virtualMachine = maquina
        }
        if vista.capturesSystemKeys != capturarAtajos {
            vista.capturesSystemKeys = capturarAtajos
        }
    }
}

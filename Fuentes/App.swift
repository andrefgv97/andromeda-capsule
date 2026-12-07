import SwiftUI
import AppKit

@main
struct AndromedaCapsuleApp: App {
    @NSApplicationDelegateAdaptor(DelegadoApp.self) private var delegado
    @StateObject private var biblioteca = Biblioteca.compartida
    @StateObject private var ajustes = Ajustes.compartidos
    @StateObject private var actualizador = Actualizador.compartido

    var body: some Scene {
        WindowGroup("Andromeda Capsule") {
            VistaPrincipal()
                .environmentObject(biblioteca)
                .environmentObject(ajustes)
                .environmentObject(actualizador)
                .frame(minWidth: 1100, minHeight: 720)
        }
        .defaultSize(width: 1360, height: 880)
        .commands {
            CommandGroup(after: .appInfo) {
                Button(ajustes.t("Buscar actualizaciones…", "Check for Updates…")) {
                    actualizador.buscar(manual: true)
                }
            }
            CommandGroup(replacing: .newItem) {
                Button(ajustes.t("Nueva cápsula…", "New capsule…")) {
                    biblioteca.mostrarNuevaCapsula = true
                }
                .keyboardShortcut("n", modifiers: .command)
                Button(ajustes.t("Importar cápsula…", "Import capsule…")) {
                    biblioteca.importar()
                }
            }
        }
    }
}

final class DelegadoApp: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if ModoPrueba.activo {
            ModoPrueba.arrancar()
        } else {
            Actualizador.compartido.arrancar()
        }
        // Si la app sigue en pie a los pocos segundos, el arranque fue sano.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            Ajustes.arranqueSano()
        }
    }

    /// Si hay una versión nueva lista, se instala al cerrar la app.
    func applicationWillTerminate(_ notification: Notification) {
        Ajustes.arranqueSano()
        Actualizador.compartido.instalarAlSalir()
    }

    /// Si hay cápsulas encendidas, pregunta antes de salir: cerrar la app las apaga de golpe.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Biblioteca.compartida.capsulasActivas.isEmpty {
            return .terminateNow
        }
        let a = Ajustes.compartidos
        let alerta = NSAlert()
        alerta.alertStyle = .warning
        alerta.messageText = a.t("Hay cápsulas encendidas", "Some capsules are still running")
        alerta.informativeText = a.t(
            "Si sales ahora se apagarán de golpe, como si les quitaras la corriente, y podrías perder lo que no se haya guardado dentro. Apágalas o suspéndelas primero.",
            "If you quit now they will power off abruptly, as if unplugged, and unsaved work inside them could be lost. Shut them down or suspend them first.")
        alerta.addButton(withTitle: a.t("Cancelar", "Cancel"))
        alerta.addButton(withTitle: a.t("Salir de todos modos", "Quit anyway"))
        return alerta.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

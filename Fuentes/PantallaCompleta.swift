import SwiftUI
import AppKit

/// Pantalla completa de la cápsula: Linux ocupa toda la pantalla de la Mac, sin la consola alrededor.
///
/// Se entra con el botón «Pantalla completa» de la barra de mandos, con el botón verde de la ventana o con ⌃⌘F,
/// siempre que la cápsula elegida esté en órbita. Se sale llevando el cursor al borde superior de la pantalla:
/// ahí aparecen la barra de menús de macOS y la barra de la app con «Salir de pantalla completa».
final class ModoPantallaCompleta: ObservableObject {
    static let compartido = ModoPantallaCompleta()

    /// La pantalla de la cápsula se muestra sola: sin barra lateral, cabecera ni instrumentos.
    @Published private(set) var soloPantalla = false
    /// La barra para salir; aparece al llevar el cursor al borde superior de la pantalla.
    @Published private(set) var barraVisible = false
    /// El letrero que explica cómo salir; se muestra unos segundos al entrar.
    @Published private(set) var pistaVisible = false
    /// Solo para la prueba automática: enseña la barra y el letrero sobre la consola, para revisar su aspecto.
    @Published private(set) var muestra = false

    /// La ventana principal de la app. La avisa `LectorVentana` en cuanto existe.
    weak var ventana: NSWindow? {
        didSet {
            if ventana !== oldValue {
                observarVentana()
            }
        }
    }

    /// Hasta dónde puede bajar el cursor, desde el borde superior, sin que la barra se esconda.
    private static let altoZona: CGFloat = 150

    private var observadores: [NSObjectProtocol] = []
    private var reloj: Timer?
    private var ultimaVezEnZona = Date.distantPast
    private var turnoPista = 0

    private init() {}

    private var hayCapsulaEnOrbita: Bool {
        let biblioteca = Biblioteca.compartida
        guard let id = biblioteca.seleccion else { return false }
        return biblioteca.activas.contains(id)
    }

    // MARK: - Entrar y salir

    /// Botón «Pantalla completa»: deja sola la pantalla de la cápsula y lleva la ventana a pantalla completa.
    func entrar() {
        guard hayCapsulaEnOrbita else { return }
        if ventana == nil {
            ventana = NSApp.mainWindow ?? NSApp.keyWindow
        }
        mostrarSoloPantalla()
        if let ventana = ventana, !ventana.styleMask.contains(.fullScreen) {
            ventana.toggleFullScreen(nil)
        }
    }

    /// Botón «Salir de pantalla completa»: vuelve la consola y la ventana regresa a su tamaño.
    func salir() {
        volverALaConsola()
        if let ventana = ventana, ventana.styleMask.contains(.fullScreen) {
            ventana.toggleFullScreen(nil)
        }
    }

    /// La cápsula se apagó (o dejó de estar elegida): ya no hay pantalla que mostrar.
    func capsulaFueraDeOrbita() {
        guard soloPantalla else { return }
        salir()
    }

    /// Solo para la prueba automática.
    func mostrarMuestra(_ visible: Bool) {
        muestra = visible
        barraVisible = visible
        pistaVisible = visible
    }

    private func mostrarSoloPantalla() {
        guard !soloPantalla else { return }
        soloPantalla = true
        barraVisible = false
        ultimaVezEnZona = Date.distantPast
        mostrarPista()
        iniciarReloj()
    }

    private func volverALaConsola() {
        guard soloPantalla else { return }
        soloPantalla = false
        barraVisible = false
        pistaVisible = false
        turnoPista += 1
        reloj?.invalidate()
        reloj = nil
    }

    /// El letrero de ayuda se queda unos segundos y se desvanece solo.
    private func mostrarPista() {
        turnoPista += 1
        let turno = turnoPista
        pistaVisible = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self = self, self.turnoPista == turno else { return }
            withAnimation(.easeOut(duration: 0.6)) {
                self.pistaVisible = false
            }
        }
    }

    // MARK: - La ventana

    /// Si la ventana entra a pantalla completa por el botón verde o por el menú, también se queda sola la pantalla
    /// de la cápsula; al salir, por el camino que sea, vuelve la consola.
    private func observarVentana() {
        let centro = NotificationCenter.default
        for observador in observadores {
            centro.removeObserver(observador)
        }
        observadores = []
        guard let ventana = ventana else { return }
        let alEntrar = centro.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: ventana, queue: .main) { [weak self] _ in
            guard let self = self, self.hayCapsulaEnOrbita else { return }
            self.mostrarSoloPantalla()
        }
        let alSalir = centro.addObserver(forName: NSWindow.willExitFullScreenNotification, object: ventana, queue: .main) { [weak self] _ in
            self?.volverALaConsola()
        }
        observadores = [alEntrar, alSalir]
    }

    // MARK: - El cursor en el borde superior

    private func iniciarReloj() {
        reloj?.invalidate()
        let nuevo = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            self?.revisarCursor()
        }
        RunLoop.main.add(nuevo, forMode: .common)
        reloj = nuevo
    }

    /// Muestra la barra cuando el cursor toca el borde superior de la pantalla y la esconde poco después de que se
    /// aleja. Se pregunta la posición del cursor cada tanto, sin poner nada encima de Linux que le robe los clics.
    private func revisarCursor() {
        guard soloPantalla, let pantalla = ventana?.screen ?? NSScreen.main else { return }
        let cursor = NSEvent.mouseLocation
        let marco = pantalla.frame
        let enEstaPantalla = cursor.x >= marco.minX && cursor.x <= marco.maxX && cursor.y >= marco.minY
        let distancia = enEstaPantalla ? marco.maxY - cursor.y : CGFloat.greatestFiniteMagnitude
        let ahora = Date()
        if distancia <= 3 {
            ultimaVezEnZona = ahora
            if !barraVisible {
                withAnimation(.easeOut(duration: 0.2)) {
                    barraVisible = true
                }
            }
        } else if barraVisible {
            if distancia <= ModoPantallaCompleta.altoZona {
                ultimaVezEnZona = ahora
            } else if ahora.timeIntervalSince(ultimaVezEnZona) > 1.2 {
                withAnimation(.easeIn(duration: 0.25)) {
                    barraVisible = false
                }
            }
        }
    }
}

/// Le avisa al modo de pantalla completa cuál es la ventana principal de la app.
struct LectorVentana: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        VistaLectora(frame: .zero)
    }

    func updateNSView(_ vista: NSView, context: Context) {}

    final class VistaLectora: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let ventana = window {
                ModoPantallaCompleta.compartido.ventana = ventana
            }
        }
    }
}

/// Lo que flota sobre Linux a pantalla completa: la barra para salir, arriba, y el letrero de ayuda, abajo.
struct CapaPantallaCompleta: View {
    @ObservedObject var modo: ModoPantallaCompleta
    @ObservedObject var control: ControladorCapsula

    var body: some View {
        VStack(spacing: 0) {
            if modo.barraVisible {
                // Debajo de la barra de menús y de la barra de título, que macOS también deja ver en ese borde.
                BarraPantallaCompleta(control: control) {
                    modo.salir()
                }
                .padding(.top, 62)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer(minLength: 0)
            if modo.pistaVisible {
                PistaPantallaCompleta(conAtajo: !control.config.atajosDelSistema)
                    .padding(.bottom, 70)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Barra de mando para salir de la pantalla completa: el parche de la misión, su nombre, el tiempo de misión
/// y el botón de salida.
struct BarraPantallaCompleta: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    let alSalir: () -> Void

    var body: some View {
        let a = ajustes
        let tema = a.tema
        HStack(spacing: 14) {
            ParcheMision(nombre: control.config.nombre, tamano: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(control.config.nombre)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tema.texto)
                    .lineLimit(1)
                TiempoMision(inicio: control.inicioMision)
            }
            .frame(maxWidth: 240, alignment: .leading)
            Button(a.t("Salir de pantalla completa", "Exit full screen"), action: alSalir)
                .buttonStyle(EstiloBotonConsola(tono: .principal))
        }
        .panelConsola(relleno: 10)
        // Fondo macizo detrás del panel: encima de Linux tiene que leerse con cualquier transparencia elegida.
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tema.panel))
        .fixedSize()
    }
}

/// Letrero que aparece unos segundos al entrar a pantalla completa y dice cómo salir.
struct PistaPantallaCompleta: View {
    @EnvironmentObject var ajustes: Ajustes
    /// Con los atajos del sistema mandados a Linux, ⌃⌘F ya no llega a la app: solo queda el cursor.
    let conAtajo: Bool

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(spacing: 6) {
            Rotulo(texto: a.t("Pantalla completa", "Full screen"), tamano: 12)
            Text(conAtajo
                 ? a.t("Para salir, lleva el cursor al borde de arriba o pulsa ⌃⌘F.",
                       "To exit, move the pointer to the top edge or press ⌃⌘F.")
                 : a.t("Para salir, lleva el cursor al borde de arriba.",
                       "To exit, move the pointer to the top edge."))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tema.texto)
        }
        .panelConsola(relleno: 14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tema.panel))
        .fixedSize()
    }
}

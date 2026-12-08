import Accelerate
import AppKit
import CoreVideo
import IOSurface
import QuartzCore

/// La pantalla de Linux en la ventana del motor. Muestra los cuadros que manda libkrun y le pasa a Linux el
/// teclado, el puntero (como tableta: va justo donde está el de la Mac) y la rueda.
final class VistaMaquina: NSView {
    private let video: SalidaVideo
    private let teclado: DispositivoEntrada
    private let tableta: DispositivoEntrada

    /// Se llama cuando cambia el tamaño de la imagen de Linux (en pixeles). El segundo valor dice si es la primera.
    var alCambiarImagen: ((CGSize, Bool) -> Void)?

    /// La esclusa de la cápsula: lo que se suelta en la ventana se copia ahí y aparece en Linux (nil: sin esclusa).
    var esclusa: URL? {
        didSet {
            if esclusa != nil {
                registerForDraggedTypes([.fileURL])
            } else {
                unregisterDraggedTypes()
            }
        }
    }

    private var superficies: [IOSurface] = []
    private var siguienteSuperficie = 0
    private(set) var tamanoImagen: CGSize?
    private var enlace: CADisplayLink?
    private var monitorTeclado: Any?
    private var zonaRaton: NSTrackingArea?
    private var teclasAbajo = Set<UInt16>()
    private var botonesAbajo = Set<UInt16>()
    private var restoRuedaY: CGFloat = 0
    private var restoRuedaX: CGFloat = 0
    private var muescasY = 0
    private var muescasX = 0
    private let letrero = CATextLayer()
    private let fondoLetrero = CALayer()

    init(video: SalidaVideo, teclado: DispositivoEntrada, tableta: DispositivoEntrada, mensaje: String) {
        self.video = video
        self.teclado = teclado
        self.tableta = tableta
        super.init(frame: NSRect(x: 0, y: 0, width: 960, height: 600))
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        if let capa = layer {
            capa.backgroundColor = NSColor.black.cgColor
            capa.contentsGravity = .resizeAspect
            capa.magnificationFilter = .linear
            capa.minificationFilter = .linear
            fondoLetrero.backgroundColor = NSColor(white: 0, alpha: 0.72).cgColor
            fondoLetrero.cornerRadius = 14
            fondoLetrero.borderColor = NSColor(white: 1, alpha: 0.12).cgColor
            fondoLetrero.borderWidth = 1
            capa.addSublayer(fondoLetrero)
            letrero.alignmentMode = .center
            letrero.isWrapped = true
            letrero.foregroundColor = NSColor(white: 0.92, alpha: 1).cgColor
            letrero.font = NSFont.systemFont(ofSize: 15, weight: .medium)
            letrero.fontSize = 15
            capa.addSublayer(letrero)
        }
        mostrarMensaje(mensaje)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) no se usa")
    }

    deinit {
        if let monitorTeclado {
            NSEvent.removeMonitor(monitorTeclado)
        }
    }

    override var acceptsFirstResponder: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    // MARK: - Soltar archivos en la ventana (van a la esclusa)

    private func archivos(_ arrastre: NSDraggingInfo) -> [URL] {
        guard let esclusa else { return [] }
        let opciones: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let objetos = arrastre.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: opciones) ?? []
        // Lo que ya está en la esclusa (o la esclusa misma) no se vuelve a copiar.
        let dentro = esclusa.standardizedFileURL.path
        return objetos.compactMap { $0 as? URL }.filter { url in
            let ruta = url.standardizedFileURL.path
            return ruta != dentro && !ruta.hasPrefix(dentro + "/")
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        archivos(sender).isEmpty ? [] : NSDragOperation.copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        archivos(sender).isEmpty ? [] : NSDragOperation.copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = archivos(sender)
        guard let esclusa, !urls.isEmpty else { return false }
        Cargamento.copiar(urls, a: esclusa)
        return true
    }

    override func updateLayer() {
        // La imagen la pone refrescar(_:) en cada cuadro; aquí no se dibuja nada.
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let ventana = window else { return }
        letrero.contentsScale = ventana.backingScaleFactor
        if enlace == nil {
            let nuevo = displayLink(target: self, selector: #selector(refrescar(_:)))
            nuevo.add(to: .main, forMode: .common)
            enlace = nuevo
        }
        if monitorTeclado == nil {
            // Con la ventana activa, todo el teclado es para Linux, también ⌘Q, ⌘W o ⌘Tab dentro de la ventana:
            // macOS no manda a las vistas las teclas que suelta con ⌘ apretada, así que se toman aquí.
            monitorTeclado = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] evento in
                guard let self, let ventana = self.window, evento.window === ventana, ventana.isKeyWindow,
                      ventana.attachedSheet == nil else { return evento }
                self.manejarTecla(evento)
                return nil
            }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(ventanaInactiva(_:)),
                                               name: NSWindow.didResignKeyNotification, object: ventana)
    }

    override func layout() {
        super.layout()
        colocarLetrero()
    }

    // MARK: - Letrero (mientras arranca o se apaga)

    func mostrarMensaje(_ texto: String?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        letrero.string = texto ?? ""
        letrero.isHidden = texto == nil
        fondoLetrero.isHidden = texto == nil
        colocarLetrero()
        CATransaction.commit()
    }

    private func colocarLetrero() {
        let ancho = min(bounds.width - 40, 520)
        guard ancho > 40 else { return }
        let texto = (letrero.string as? String) ?? ""
        let atributos: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .medium)]
        let medida = (texto as NSString).boundingRect(with: NSSize(width: ancho - 36, height: 400),
                                                      options: [.usesLineFragmentOrigin], attributes: atributos,
                                                      context: nil)
        let alto = ceil(medida.height) + 4
        let marcoTexto = NSRect(x: (bounds.width - (ancho - 36)) / 2, y: (bounds.height - alto) / 2,
                                width: ancho - 36, height: alto)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        letrero.frame = marcoTexto
        fondoLetrero.frame = marcoTexto.insetBy(dx: -18, dy: -16)
        CATransaction.commit()
    }

    // MARK: - Imagen

    @objc private func refrescar(_ enlace: CADisplayLink) {
        guard let tomado = video.tomar() else { return }
        defer { video.soltar(tomado.generacion) }
        mostrar(tomado.cuadro)
    }

    private func mostrar(_ cuadro: Cuadro) {
        if superficies.first.map({ $0.width != cuadro.ancho || $0.height != cuadro.alto }) ?? true {
            let propiedades: [IOSurfacePropertyKey: Any] = [
                .width: cuadro.ancho,
                .height: cuadro.alto,
                .bytesPerElement: 4,
                .pixelFormat: kCVPixelFormatType_32BGRA,
            ]
            superficies = (0..<3).compactMap { _ in IOSurface(properties: propiedades) }
            siguienteSuperficie = 0
            guard superficies.count == 3 else {
                Registro.escribir("No pude crear las superficies de \(cuadro.ancho)×\(cuadro.alto)")
                superficies = []
                return
            }
            let nuevo = CGSize(width: cuadro.ancho, height: cuadro.alto)
            let primera = tamanoImagen == nil
            tamanoImagen = nuevo
            alCambiarImagen?(nuevo, primera)
        }
        let superficie = superficies[siguienteSuperficie]
        siguienteSuperficie = (siguienteSuperficie + 1) % superficies.count
        _ = superficie.lock(options: [], seed: nil)
        var origen = vImage_Buffer(data: cuadro.memoria, height: vImagePixelCount(cuadro.alto),
                                   width: vImagePixelCount(cuadro.ancho), rowBytes: cuadro.bytesPorFila)
        var destino = vImage_Buffer(data: superficie.baseAddress, height: vImagePixelCount(cuadro.alto),
                                    width: vImagePixelCount(cuadro.ancho), rowBytes: superficie.bytesPerRow)
        // El cuarto byte de cada pixel queda en 255: Linux casi siempre manda BGRX, y con X en cero la ventana
        // tomaría la imagen por transparente.
        let sinFlags = vImage_Flags(kvImageNoFlags)
        if let mapa = FormatoPixel.permutacion(cuadro.formato) {
            _ = vImagePermuteChannels_ARGB8888(&origen, &destino, mapa, sinFlags)
            var mismo = destino
            _ = vImageOverwriteChannelsWithScalar_ARGB8888(255, &destino, &mismo, 0x1, sinFlags)
        } else {
            _ = vImageOverwriteChannelsWithScalar_ARGB8888(255, &origen, &destino, 0x1, sinFlags)
        }
        _ = superficie.unlock(options: [], seed: nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = superficie
        CATransaction.commit()
    }

    /// Dónde queda la imagen de Linux dentro de la vista (centrada y sin deformarse).
    private func marcoImagen() -> NSRect {
        guard let tamano = tamanoImagen, tamano.width > 0, tamano.height > 0 else { return bounds }
        let escala = min(bounds.width / tamano.width, bounds.height / tamano.height)
        let ancho = tamano.width * escala
        let alto = tamano.height * escala
        return NSRect(x: (bounds.width - ancho) / 2, y: (bounds.height - alto) / 2, width: ancho, height: alto)
    }

    // MARK: - Puntero

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let zonaRaton {
            removeTrackingArea(zonaRaton)
        }
        let nueva = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                   owner: self, userInfo: nil)
        addTrackingArea(nueva)
        zonaRaton = nueva
    }

    private func posicion(_ evento: NSEvent) -> (x: Int32, y: Int32)? {
        let punto = convert(evento.locationInWindow, from: nil)
        let marco = marcoImagen()
        guard marco.width > 0, marco.height > 0 else { return nil }
        let x = min(max((punto.x - marco.minX) / marco.width, 0), 1)
        let y = min(max((marco.maxY - punto.y) / marco.height, 0), 1)
        let maximo = CGFloat(Evdev.ABS_MAXIMO)
        return (Int32((x * maximo).rounded()), Int32((y * maximo).rounded()))
    }

    private func moverPuntero(_ evento: NSEvent) {
        guard let punto = posicion(evento) else { return }
        tableta.enviar([(Evdev.EV_ABS, Evdev.ABS_X, punto.x), (Evdev.EV_ABS, Evdev.ABS_Y, punto.y)])
    }

    private func boton(_ codigo: UInt16, abajo: Bool, _ evento: NSEvent) {
        if abajo {
            window?.makeFirstResponder(self)
        }
        var eventos: [EventoLinux] = []
        if let punto = posicion(evento) {
            eventos.append((Evdev.EV_ABS, Evdev.ABS_X, punto.x))
            eventos.append((Evdev.EV_ABS, Evdev.ABS_Y, punto.y))
        }
        eventos.append((Evdev.EV_KEY, codigo, abajo ? 1 : 0))
        if abajo {
            botonesAbajo.insert(codigo)
        } else {
            botonesAbajo.remove(codigo)
        }
        tableta.enviar(eventos)
    }

    override func mouseMoved(with event: NSEvent) { moverPuntero(event) }
    override func mouseDragged(with event: NSEvent) { moverPuntero(event) }
    override func rightMouseDragged(with event: NSEvent) { moverPuntero(event) }
    override func otherMouseDragged(with event: NSEvent) { moverPuntero(event) }
    override func mouseDown(with event: NSEvent) { boton(Evdev.BTN_LEFT, abajo: true, event) }
    override func mouseUp(with event: NSEvent) { boton(Evdev.BTN_LEFT, abajo: false, event) }
    override func rightMouseDown(with event: NSEvent) { boton(Evdev.BTN_RIGHT, abajo: true, event) }
    override func rightMouseUp(with event: NSEvent) { boton(Evdev.BTN_RIGHT, abajo: false, event) }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { boton(Evdev.BTN_MIDDLE, abajo: true, event) }
    }

    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2 { boton(Evdev.BTN_MIDDLE, abajo: false, event) }
    }

    /// La rueda va en unidades de alta resolución (120 por muesca) y, para los programas viejos, también en
    /// muescas enteras. Con el trackpad, unos 30 puntos de desplazamiento cuentan como una muesca.
    override func scrollWheel(with event: NSEvent) {
        let factor: CGFloat = event.hasPreciseScrollingDeltas ? 4 : 120
        var eventos: [EventoLinux] = []

        let pasoY = event.scrollingDeltaY * factor + restoRuedaY
        let enterosY = pasoY.rounded(.towardZero)
        restoRuedaY = pasoY - enterosY
        if enterosY != 0 {
            let alta = Int(max(min(enterosY, 100_000), -100_000))
            eventos.append((Evdev.EV_REL, Evdev.REL_WHEEL_HI_RES, Int32(alta)))
            muescasY += alta
            let muescas = muescasY / 120
            if muescas != 0 {
                eventos.append((Evdev.EV_REL, Evdev.REL_WHEEL, Int32(muescas)))
                muescasY -= muescas * 120
            }
        }

        // En Linux, la rueda horizontal positiva va a la derecha; en la Mac, al revés.
        let pasoX = -event.scrollingDeltaX * factor + restoRuedaX
        let enterosX = pasoX.rounded(.towardZero)
        restoRuedaX = pasoX - enterosX
        if enterosX != 0 {
            let alta = Int(max(min(enterosX, 100_000), -100_000))
            eventos.append((Evdev.EV_REL, Evdev.REL_HWHEEL_HI_RES, Int32(alta)))
            muescasX += alta
            let muescas = muescasX / 120
            if muescas != 0 {
                eventos.append((Evdev.EV_REL, Evdev.REL_HWHEEL, Int32(muescas)))
                muescasX -= muescas * 120
            }
        }
        tableta.enviar(eventos)
    }

    // MARK: - Teclado

    private func manejarTecla(_ evento: NSEvent) {
        switch evento.type {
        case .keyDown:
            // Linux repite sola la tecla que se queda apretada; las repeticiones de macOS se ignoran.
            guard !evento.isARepeat, let codigo = Teclado.codigoLinux(evento.keyCode) else { return }
            teclasAbajo.insert(codigo)
            teclado.enviar([(Evdev.EV_KEY, codigo, 1)])
        case .keyUp:
            guard let codigo = Teclado.codigoLinux(evento.keyCode) else { return }
            teclasAbajo.remove(codigo)
            teclado.enviar([(Evdev.EV_KEY, codigo, 0)])
        case .flagsChanged:
            modificadora(evento)
        default:
            break
        }
    }

    private func modificadora(_ evento: NSEvent) {
        guard let codigo = Teclado.codigoLinux(evento.keyCode) else { return }
        if evento.keyCode == Teclado.bloqMayus {
            // macOS solo avisa cuando Bloq Mayús cambia de estado: para Linux es apretarla y soltarla.
            teclado.enviar([(Evdev.EV_KEY, codigo, 1)])
            teclado.enviar([(Evdev.EV_KEY, codigo, 0)])
            return
        }
        guard let mascara = Teclado.mascaras[evento.keyCode] else { return }
        let abajo = (evento.modifierFlags.rawValue & mascara) != 0
        guard abajo != teclasAbajo.contains(codigo) else { return }
        if abajo {
            teclasAbajo.insert(codigo)
        } else {
            teclasAbajo.remove(codigo)
        }
        teclado.enviar([(Evdev.EV_KEY, codigo, abajo ? 1 : 0)])
    }

    /// Al cambiar a otra ventana, Linux suelta todo lo que estaba apretado (si no, una tecla se quedaría pegada).
    @objc private func ventanaInactiva(_ aviso: Notification) {
        for codigo in teclasAbajo {
            teclado.enviar([(Evdev.EV_KEY, codigo, 0)])
        }
        teclasAbajo.removeAll()
        for codigo in botonesAbajo {
            tableta.enviar([(Evdev.EV_KEY, codigo, 0)])
        }
        botonesAbajo.removeAll()
    }
}

import CKrun
import Foundation

/// Un cuadro de imagen: libkrun copia en él lo que Linux muestra en pantalla (fila tras fila, 4 bytes por pixel).
final class Cuadro {
    let ancho: Int
    let alto: Int
    let formato: UInt32
    let bytesPorFila: Int
    let tamano: Int
    let memoria: UnsafeMutableRawPointer

    init(ancho: Int, alto: Int, formato: UInt32) {
        self.ancho = ancho
        self.alto = alto
        self.formato = formato
        bytesPorFila = ancho * 4
        tamano = bytesPorFila * alto
        memoria = UnsafeMutableRawPointer.allocate(byteCount: max(tamano, 1), alignment: 16384)
        memoria.initializeMemory(as: UInt8.self, repeating: 0, count: max(tamano, 1))
    }

    deinit {
        memoria.deallocate()
    }
}

/// Cómo vienen ordenados los bytes de cada pixel y cómo dejarlos en BGRA, el orden de la ventana.
enum FormatoPixel {
    /// El reacomodo de bytes para pasar a BGRA, o nil si el cuadro ya viene en BGRA (o BGRX).
    static func permutacion(_ formato: UInt32) -> [UInt8]? {
        switch Int32(bitPattern: formato) {
        case KRUN_DISPLAY_FORMAT_A8R8G8B8_UNORM, KRUN_DISPLAY_FORMAT_X8R8G8B8_UNORM:
            return [3, 2, 1, 0]
        case KRUN_DISPLAY_FORMAT_R8G8B8A8_UNORM, KRUN_DISPLAY_FORMAT_R8G8B8X8_UNORM:
            return [2, 1, 0, 3]
        case KRUN_DISPLAY_FORMAT_X8B8G8R8_UNORM, KRUN_DISPLAY_FORMAT_A8B8G8R8_UNORM:
            return [1, 2, 3, 0]
        default:
            return nil
        }
    }

    static func nombre(_ formato: UInt32) -> String {
        switch Int32(bitPattern: formato) {
        case KRUN_DISPLAY_FORMAT_B8G8R8A8_UNORM: return "B8G8R8A8"
        case KRUN_DISPLAY_FORMAT_B8G8R8X8_UNORM: return "B8G8R8X8"
        case KRUN_DISPLAY_FORMAT_A8R8G8B8_UNORM: return "A8R8G8B8"
        case KRUN_DISPLAY_FORMAT_X8R8G8B8_UNORM: return "X8R8G8B8"
        case KRUN_DISPLAY_FORMAT_R8G8B8A8_UNORM: return "R8G8B8A8"
        case KRUN_DISPLAY_FORMAT_X8B8G8R8_UNORM: return "X8B8G8R8"
        case KRUN_DISPLAY_FORMAT_A8B8G8R8_UNORM: return "A8B8G8R8"
        case KRUN_DISPLAY_FORMAT_R8G8B8X8_UNORM: return "R8G8B8X8"
        default: return "formato \(formato)"
        }
    }
}

/// La salida de video del motor. libkrun deja cada cuadro aquí desde su hilo de GPU (sin esperar a nadie) y la
/// ventana toma el más reciente en cada refresco de la pantalla. Hay tres cuadros: libkrun nunca escribe en el que
/// está listo para mostrarse ni en el que la ventana está copiando.
final class SalidaVideo {
    private let candado = NSLock()
    private var cuadros: [Cuadro] = []
    private var escribiendo: Int?
    private var listo: Int?
    private var copiando: Int?
    private var generacion = 0
    private var recibidos: UInt64 = 0

    /// Cuántos cuadros ha mandado Linux desde que arrancó.
    var cuadrosRecibidos: UInt64 {
        candado.lock()
        defer { candado.unlock() }
        return recibidos
    }

    // MARK: - Hilo de GPU de libkrun

    fileprivate func configurar(_ salida: UInt32, ancho: UInt32, alto: UInt32, formato: UInt32) -> Int32 {
        guard salida == 0 else { return KRUN_DISPLAY_ERR_INVALID_SCANOUT_ID }
        guard ancho > 0, alto > 0, ancho <= 16384, alto <= 16384 else { return KRUN_DISPLAY_ERR_INVALID_PARAM }
        candado.lock()
        defer { candado.unlock() }
        if let primero = cuadros.first, primero.ancho == Int(ancho), primero.alto == Int(alto), primero.formato == formato {
            return 0
        }
        cuadros = (0..<3).map { _ in Cuadro(ancho: Int(ancho), alto: Int(alto), formato: formato) }
        escribiendo = nil
        listo = nil
        copiando = nil
        generacion += 1
        Registro.escribir("Pantalla de Linux: \(ancho)×\(alto), \(FormatoPixel.nombre(formato))")
        return 0
    }

    fileprivate func desactivar(_ salida: UInt32) -> Int32 {
        guard salida == 0 else { return KRUN_DISPLAY_ERR_INVALID_SCANOUT_ID }
        candado.lock()
        defer { candado.unlock() }
        cuadros = []
        escribiendo = nil
        listo = nil
        copiando = nil
        generacion += 1
        return 0
    }

    fileprivate func reservar(_ salida: UInt32, _ buffer: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?,
                              _ tamano: UnsafeMutablePointer<Int>?) -> Int32 {
        guard salida == 0 else { return KRUN_DISPLAY_ERR_INVALID_SCANOUT_ID }
        candado.lock()
        defer { candado.unlock() }
        guard !cuadros.isEmpty else { return KRUN_DISPLAY_ERR_INVALID_SCANOUT_ID }
        for indice in cuadros.indices where indice != listo && indice != copiando {
            escribiendo = indice
            buffer?.pointee = cuadros[indice].memoria.assumingMemoryBound(to: UInt8.self)
            tamano?.pointee = cuadros[indice].tamano
            return Int32(indice)
        }
        return KRUN_DISPLAY_ERR_OUT_OF_BUFFERS
    }

    fileprivate func presentar(_ salida: UInt32, _ cuadro: UInt32) -> Int32 {
        guard salida == 0 else { return KRUN_DISPLAY_ERR_INVALID_SCANOUT_ID }
        candado.lock()
        defer { candado.unlock() }
        guard let actual = escribiendo, actual == Int(cuadro) else { return KRUN_DISPLAY_ERR_INVALID_PARAM }
        escribiendo = nil
        listo = actual
        recibidos &+= 1
        return 0
    }

    // MARK: - Hilo principal

    /// El cuadro más reciente que aún no se ha mostrado. Mientras la ventana lo copia, libkrun no lo toca:
    /// al terminar hay que llamar a soltar(_:) con la misma generación.
    func tomar() -> (cuadro: Cuadro, generacion: Int)? {
        candado.lock()
        defer { candado.unlock() }
        guard let indice = listo else { return nil }
        listo = nil
        copiando = indice
        return (cuadros[indice], generacion)
    }

    func soltar(_ generacionTomada: Int) {
        candado.lock()
        defer { candado.unlock() }
        if generacionTomada == generacion {
            copiando = nil
        }
    }

    // MARK: - Registro en libkrun

    fileprivate static func de(_ instancia: UnsafeMutableRawPointer?) -> SalidaVideo {
        Unmanaged<SalidaVideo>.fromOpaque(instancia!).takeUnretainedValue()
    }

    /// Le presenta esta salida de video a libkrun. Queda retenida mientras viva el proceso.
    func conectar(_ contexto: UInt32) throws {
        var salida = krun_display_backend()
        salida.features = UInt64(KRUN_DISPLAY_FEATURE_BASIC_FRAMEBUFFER)
        salida.create_userdata = Unmanaged.passRetained(self).toOpaque()
        salida.create = { instancia, datos, _ in
            instancia?.pointee = UnsafeMutableRawPointer(mutating: datos)
            return 0
        }
        var funciones = krun_display_basic_framebuffer_vtable()
        funciones.destroy = { _ in 0 }
        funciones.disable_scanout = { instancia, numero in
            SalidaVideo.de(instancia).desactivar(numero)
        }
        funciones.configure_scanout = { instancia, numero, _, _, ancho, alto, formato in
            SalidaVideo.de(instancia).configurar(numero, ancho: ancho, alto: alto, formato: formato)
        }
        funciones.alloc_frame = { instancia, numero, buffer, tamano in
            SalidaVideo.de(instancia).reservar(numero, buffer, tamano)
        }
        funciones.present_frame = { instancia, numero, cuadro, _ in
            SalidaVideo.de(instancia).presentar(numero, cuadro)
        }
        salida.vtable.basic_framebuffer = funciones
        let resultado = krun_set_display_backend(contexto, &salida, MemoryLayout<krun_display_backend>.size)
        if resultado < 0 {
            throw FallaMotor.libkrun("krun_set_display_backend", resultado)
        }
    }
}

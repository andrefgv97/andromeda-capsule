import Carbon.HIToolbox
import CKrun
import Darwin
import Foundation

/// Códigos de los eventos de entrada de Linux (linux/input-event-codes.h) que usa el motor.
enum Evdev {
    static let EV_SYN: UInt16 = 0x00
    static let EV_KEY: UInt16 = 0x01
    static let EV_REL: UInt16 = 0x02
    static let EV_ABS: UInt16 = 0x03
    static let EV_MSC: UInt16 = 0x04
    static let EV_REP: UInt16 = 0x14
    static let SYN_REPORT: UInt16 = 0x00
    static let REL_HWHEEL: UInt16 = 0x06
    static let REL_WHEEL: UInt16 = 0x08
    static let REL_WHEEL_HI_RES: UInt16 = 0x0b
    static let REL_HWHEEL_HI_RES: UInt16 = 0x0c
    static let ABS_X: UInt16 = 0x00
    static let ABS_Y: UInt16 = 0x01
    static let MSC_SCAN: UInt16 = 0x04
    static let BTN_LEFT: UInt16 = 0x110
    static let BTN_RIGHT: UInt16 = 0x111
    static let BTN_MIDDLE: UInt16 = 0x112
    static let BUS_VIRTUAL: UInt16 = 0x06
    /// La tableta reporta posiciones de 0 a este valor en cada eje.
    static let ABS_MAXIMO: Int32 = 32767
}

/// Un evento de Linux: tipo, código y valor.
typealias EventoLinux = (tipo: UInt16, codigo: UInt16, valor: Int32)

/// Traduce las teclas de la Mac a las de Linux.
enum Teclado {
    /// En los teclados ISO (como el de español de Latinoamérica) macOS reporta la tecla a la izquierda del 1
    /// como kVK_ISO_Section y la que está junto al Shift izquierdo como kVK_ANSI_Grave. En Linux son
    /// KEY_GRAVE y KEY_102ND.
    static let esISO: Bool = Int(KBGetLayoutType(Int16(LMGetKbdType()))) == Int(kKeyboardISO)

    static func codigoLinux(_ tecla: UInt16) -> UInt16? {
        switch tecla {
        case 0x0A: return esISO ? 41 : 86
        case 0x32: return esISO ? 86 : 41
        default: return tabla[tecla]
        }
    }

    /// Todas las teclas que el teclado virtual dice tener.
    static let todas: [UInt16] = Array(Set(tabla.values).union([41, 86])).sorted()

    /// Las teclas modificadoras y su bit propio en NSEvent.modifierFlags (izquierda y derecha por separado).
    static let mascaras: [UInt16: UInt] = [
        0x3B: 0x0000_0001, // Control izquierdo
        0x38: 0x0000_0002, // Shift izquierdo
        0x3C: 0x0000_0004, // Shift derecho
        0x37: 0x0000_0008, // Comando izquierdo
        0x36: 0x0000_0010, // Comando derecho
        0x3A: 0x0000_0020, // Opción izquierda
        0x3D: 0x0000_0040, // Opción derecha
        0x3E: 0x0000_2000, // Control derecho
    ]

    static let bloqMayus: UInt16 = 0x39

    /// Código de tecla de la Mac (kVK_…) → código de tecla de Linux (KEY_…).
    static let tabla: [UInt16: UInt16] = [
        0x00: 30, 0x01: 31, 0x02: 32, 0x03: 33, 0x04: 35, 0x05: 34, 0x06: 44, 0x07: 45, // A S D F H G Z X
        0x08: 46, 0x09: 47, 0x0B: 48, 0x0C: 16, 0x0D: 17, 0x0E: 18, 0x0F: 19, // C V B Q W E R
        0x10: 21, 0x11: 20, 0x12: 2, 0x13: 3, 0x14: 4, 0x15: 5, 0x16: 7, 0x17: 6, // Y T 1 2 3 4 6 5
        0x18: 13, 0x19: 10, 0x1A: 8, 0x1B: 12, 0x1C: 9, 0x1D: 11, 0x1E: 27, 0x1F: 24, // = 9 7 - 8 0 ] O
        0x20: 22, 0x21: 26, 0x22: 23, 0x23: 25, 0x24: 28, 0x25: 38, 0x26: 36, 0x27: 40, // U [ I P ↩ L J '
        0x28: 37, 0x29: 39, 0x2A: 43, 0x2B: 51, 0x2C: 53, 0x2D: 49, 0x2E: 50, 0x2F: 52, // K ; \ , / N M .
        0x30: 15, 0x31: 57, 0x33: 14, 0x35: 1, // Tab, espacio, borrar, Esc
        0x36: 126, 0x37: 125, 0x38: 42, 0x39: 58, 0x3A: 56, 0x3B: 29, 0x3C: 54, 0x3D: 100, 0x3E: 97, // modificadoras
        0x40: 187, 0x41: 83, 0x43: 55, 0x45: 78, 0x47: 69, 0x48: 115, 0x49: 114, 0x4A: 113, // F17, teclado numérico, volumen
        0x4B: 98, 0x4C: 96, 0x4E: 74, 0x4F: 188, 0x50: 189, 0x51: 117, // teclado numérico, F18, F19
        0x52: 82, 0x53: 79, 0x54: 80, 0x55: 81, 0x56: 75, 0x57: 76, 0x58: 77, 0x59: 71, // numérico 0–7
        0x5A: 190, 0x5B: 72, 0x5C: 73, 0x5D: 124, 0x5E: 89, 0x5F: 95, // F20, numérico 8–9, teclas JIS
        0x60: 63, 0x61: 64, 0x62: 65, 0x63: 61, 0x64: 66, 0x65: 67, 0x66: 123, 0x67: 87, // F5 F6 F7 F3 F8 F9 eisu F11
        0x68: 122, 0x69: 183, 0x6A: 186, 0x6B: 184, 0x6D: 68, 0x6E: 127, 0x6F: 88, // kana F13 F16 F14 F10 menú F12
        0x71: 185, 0x72: 110, 0x73: 102, 0x74: 104, 0x75: 111, 0x76: 62, 0x77: 107, // F15 insertar inicio re-pág supr F4 fin
        0x78: 60, 0x79: 109, 0x7A: 59, 0x7B: 105, 0x7C: 106, 0x7D: 108, 0x7E: 103, // F2 av-pág F1 ← → ↓ ↑
    ]
}

/// Un dispositivo de entrada virtio (teclado o tableta) que libkrun le presenta a Linux.
///
/// La ventana manda eventos desde el hilo principal; el hilo de entrada de libkrun los saca de la cola cuando
/// el extremo de lectura del tubo está listo. libkrun espera los eventos como "listo mientras haya algo" (nivel,
/// no flanco): el tubo tiene un byte mientras la cola tiene eventos y se vacía cuando la cola queda vacía.
final class DispositivoEntrada {
    let nombre: String
    let serie: String
    let ids: krun_input_device_ids
    let capacidades: [UInt16: [UInt16]]
    let ejes: [UInt16: krun_input_absinfo]
    let repeticion: Bool

    private let candado = NSLock()
    private var cola: [krun_input_event] = []
    private var siguiente = 0
    private var activo = false
    private let lectura: Int32
    private let escritura: Int32
    private static let capacidad = 4096

    init(nombre: String, serie: String, producto: UInt16, capacidades: [UInt16: [UInt16]],
         ejes: [UInt16: krun_input_absinfo] = [:], repeticion: Bool = false) {
        self.nombre = nombre
        self.serie = serie
        self.ids = krun_input_device_ids(bustype: Evdev.BUS_VIRTUAL, vendor: 0x1af4, product: producto, version: 1)
        self.capacidades = capacidades
        self.ejes = ejes
        self.repeticion = repeticion
        var extremos: [Int32] = [-1, -1]
        if pipe(&extremos) != 0 {
            FileHandle.standardError.write("No pude crear el tubo de \(nombre): \(String(cString: strerror(errno)))\n".data(using: .utf8)!)
        }
        lectura = extremos[0]
        escritura = extremos[1]
        for descriptor in extremos where descriptor >= 0 {
            _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
            _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        }
    }

    static func teclado() -> DispositivoEntrada {
        DispositivoEntrada(nombre: "Andromeda Capsule teclado", serie: "andromeda-teclado", producto: 0x0001,
                           capacidades: [Evdev.EV_KEY: Teclado.todas], repeticion: true)
    }

    /// Una tableta (posición absoluta): el puntero de Linux va justo donde está el de la Mac, sin capturarlo.
    /// Tiene exactamente los botones izquierdo, derecho y central para que Linux no la confunda con un joystick.
    static func tableta() -> DispositivoEntrada {
        let eje = krun_input_absinfo(min: 0, max: UInt32(Evdev.ABS_MAXIMO), fuzz: 0, flat: 0, res: 0)
        return DispositivoEntrada(
            nombre: "Andromeda Capsule tableta", serie: "andromeda-tableta", producto: 0x0003,
            capacidades: [
                Evdev.EV_KEY: [Evdev.BTN_LEFT, Evdev.BTN_RIGHT, Evdev.BTN_MIDDLE],
                Evdev.EV_REL: [Evdev.REL_HWHEEL, Evdev.REL_WHEEL, Evdev.REL_WHEEL_HI_RES, Evdev.REL_HWHEEL_HI_RES],
                Evdev.EV_ABS: [Evdev.ABS_X, Evdev.ABS_Y],
                Evdev.EV_MSC: [Evdev.MSC_SCAN],
            ],
            ejes: [Evdev.ABS_X: eje, Evdev.ABS_Y: eje])
    }

    // MARK: - Desde la ventana

    /// Manda un grupo de eventos seguido de SYN_REPORT. Si Linux todavía no activó el dispositivo, o la cola
    /// está llena, el grupo entero se descarta (nunca medio grupo).
    func enviar(_ eventos: [EventoLinux]) {
        guard !eventos.isEmpty else { return }
        candado.lock()
        defer { candado.unlock() }
        let pendientes = cola.count - siguiente
        guard activo, pendientes + eventos.count + 1 <= DispositivoEntrada.capacidad else { return }
        if pendientes == 0 {
            cola.removeAll(keepingCapacity: true)
            siguiente = 0
        }
        for evento in eventos {
            cola.append(krun_input_event(type: evento.tipo, code: evento.codigo, value: UInt32(bitPattern: evento.valor)))
        }
        cola.append(krun_input_event(type: Evdev.EV_SYN, code: Evdev.SYN_REPORT, value: 0))
        if pendientes == 0 {
            var uno: UInt8 = 1
            _ = write(escritura, &uno, 1)
        }
    }

    // MARK: - Desde el hilo de entrada de libkrun

    fileprivate func activar() {
        candado.lock()
        activo = true
        cola.removeAll(keepingCapacity: true)
        siguiente = 0
        vaciarTubo()
        candado.unlock()
    }

    fileprivate func sacar(_ salida: UnsafeMutablePointer<krun_input_event>) -> Int32 {
        candado.lock()
        defer { candado.unlock() }
        guard siguiente < cola.count else {
            vaciarTubo()
            return 0
        }
        salida.pointee = cola[siguiente]
        siguiente += 1
        if siguiente == cola.count {
            cola.removeAll(keepingCapacity: true)
            siguiente = 0
            vaciarTubo()
        }
        return 1
    }

    private func vaciarTubo() {
        var basura = [UInt8](repeating: 0, count: 64)
        while read(lectura, &basura, basura.count) > 0 {}
    }

    // MARK: - Lo que Linux pregunta del dispositivo

    private static func escribir(_ texto: String, _ buffer: UnsafeMutablePointer<UInt8>?, _ largo: Int) -> Int32 {
        guard let buffer else { return 0 }
        let bytes = Array(texto.utf8.prefix(largo))
        for (indice, byte) in bytes.enumerated() {
            buffer[indice] = byte
        }
        return Int32(bytes.count)
    }

    private static func mapaDeBits(_ codigos: [UInt16], _ buffer: UnsafeMutablePointer<UInt8>?, _ largo: Int) -> Int32 {
        guard let buffer, let mayor = codigos.max() else { return 0 }
        let bytes = min(Int(mayor) / 8 + 1, largo)
        for indice in 0..<bytes {
            buffer[indice] = 0
        }
        for codigo in codigos where Int(codigo) / 8 < bytes {
            buffer[Int(codigo) / 8] |= UInt8(1 << (codigo % 8))
        }
        return Int32(bytes)
    }

    fileprivate func capacidad(_ tipo: UInt8, _ buffer: UnsafeMutablePointer<UInt8>?, _ largo: Int) -> Int32 {
        if UInt16(tipo) == Evdev.EV_REP {
            // Con EV_REP (un byte en cero, como QEMU) Linux repite sola la tecla que se deja apretada.
            guard repeticion, let buffer, largo >= 1 else { return 0 }
            buffer[0] = 0
            return 1
        }
        guard let codigos = capacidades[UInt16(tipo)] else { return 0 }
        return DispositivoEntrada.mapaDeBits(codigos, buffer, largo)
    }

    fileprivate func eje(_ numero: UInt8, _ salida: UnsafeMutablePointer<krun_input_absinfo>?) -> Int32 {
        guard let salida else { return 0 }
        salida.pointee = ejes[UInt16(numero)] ?? krun_input_absinfo()
        return 0
    }

    // MARK: - Registro en libkrun

    fileprivate static func de(_ instancia: UnsafeMutableRawPointer?) -> DispositivoEntrada {
        Unmanaged<DispositivoEntrada>.fromOpaque(instancia!).takeUnretainedValue()
    }

    /// Le presenta el dispositivo a libkrun. Queda retenido mientras viva el proceso.
    func conectar(_ contexto: UInt32) throws {
        let propio = Unmanaged.passRetained(self).toOpaque()

        var configuracion = krun_input_config()
        configuracion.features = UInt64(KRUN_INPUT_CONFIG_FEATURE_QUERY)
        configuracion.create_userdata = propio
        configuracion.create = { instancia, datos, _ in
            instancia?.pointee = UnsafeMutableRawPointer(mutating: datos)
            return 0
        }
        configuracion.vtable.destroy = { _ in 0 }
        configuracion.vtable.query_device_name = { instancia, buffer, largo in
            DispositivoEntrada.escribir(DispositivoEntrada.de(instancia).nombre, buffer, largo)
        }
        configuracion.vtable.query_serial_name = { instancia, buffer, largo in
            DispositivoEntrada.escribir(DispositivoEntrada.de(instancia).serie, buffer, largo)
        }
        configuracion.vtable.query_device_ids = { instancia, ids in
            ids?.pointee = DispositivoEntrada.de(instancia).ids
            return 0
        }
        configuracion.vtable.query_event_capabilities = { instancia, tipo, buffer, largo in
            DispositivoEntrada.de(instancia).capacidad(tipo, buffer, largo)
        }
        configuracion.vtable.query_abs_info = { instancia, numero, salida in
            DispositivoEntrada.de(instancia).eje(numero, salida)
        }
        configuracion.vtable.query_properties = { _, _, _ in 0 }

        var eventos = krun_input_event_provider()
        eventos.features = UInt64(KRUN_INPUT_EVENT_PROVIDER_FEATURE_QUEUE)
        eventos.create_userdata = propio
        eventos.create = { instancia, datos, _ in
            // libkrun lo llama desde su hilo de entrada cuando Linux activa el dispositivo.
            let puntero = UnsafeMutableRawPointer(mutating: datos)
            DispositivoEntrada.de(puntero).activar()
            instancia?.pointee = puntero
            return 0
        }
        eventos.vtable.destroy = { _ in 0 }
        eventos.vtable.get_ready_efd = { instancia in
            DispositivoEntrada.de(instancia).lectura
        }
        eventos.vtable.next_event = { instancia, salida in
            guard let salida else { return KRUN_INPUT_ERR_INVALID_PARAM }
            return DispositivoEntrada.de(instancia).sacar(salida)
        }

        let resultado = krun_add_input_device(contexto, &configuracion, MemoryLayout<krun_input_config>.size,
                                              &eventos, MemoryLayout<krun_input_event_provider>.size)
        if resultado < 0 {
            throw FallaMotor.libkrun("krun_add_input_device (\(nombre))", resultado)
        }
    }
}

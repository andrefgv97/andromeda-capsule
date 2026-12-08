import AppKit
import CKrun
import Foundation

/// El portapapeles entre la Mac y Linux con el motor GPU: texto en los dos sentidos.
///
/// Habla el protocolo del agente SPICE por un puerto virtio-console llamado com.redhat.spice.0, el mismo que da el
/// motor de Apple: el spice-vdagent de Linux no nota la diferencia. Es el lado «cliente» del protocolo, como el
/// qemu-vdagent de QEMU (ui/vdagent.c), en lo mínimo: anuncia que pide el portapapeles por demanda, sin selecciones
/// (solo el portapapeles normal) y sin números de serie.
final class Portapapeles {
    static let compartido = Portapapeles()
    static let nombrePuerto = "com.redhat.spice.0"

    // Del protocolo (spice/vd_agent.h). Todo va en little endian.
    private enum Mensaje {
        static let portapapeles: UInt32 = 4          // VD_AGENT_CLIPBOARD
        static let capacidades: UInt32 = 6           // VD_AGENT_ANNOUNCE_CAPABILITIES
        static let tomar: UInt32 = 7                 // VD_AGENT_CLIPBOARD_GRAB
        static let pedir: UInt32 = 8                 // VD_AGENT_CLIPBOARD_REQUEST
        static let soltar: UInt32 = 9                // VD_AGENT_CLIPBOARD_RELEASE
    }
    private static let porDemanda: UInt32 = 1 << 5   // VD_AGENT_CAP_CLIPBOARD_BY_DEMAND
    private static let textoUTF8: UInt32 = 1         // VD_AGENT_CLIPBOARD_UTF8_TEXT
    private static let puertoCliente: UInt32 = 1     // VDP_CLIENT_PORT
    private static let encabezadoTrozo = 8           // VDIChunkHeader: puerto y tamaño
    private static let encabezadoMensaje = 20        // VDAgentMessage: protocolo, tipo, opaco (8) y tamaño
    private static let maximoTrozo = 1024
    /// Más que esto no se manda ni se recibe (como el límite de QEMU, pero más amplio para texto largo).
    private static let maximoTexto = 4 * 1024 * 1024

    /// Lo que la Mac le escribe a Linux y lo que Linux le escribe a la Mac (cada uno, un tubo).
    private var haciaLinux: Int32 = -1
    private var desdeLinux: Int32 = -1
    private let cola = DispatchQueue(label: "com.andromedaphantom.capsule.motor.portapapeles")

    // Lo siguiente se usa solo en el hilo principal.
    /// El spice-vdagent de Linux contestó y pide el portapapeles por demanda.
    private var conectado = false
    private var cuentaVista = 0
    /// El cambio del portapapeles de la Mac que hizo este motor (lo que llegó de Linux): no se le devuelve.
    private var cuentaPropia = -1
    private var textoMac: String?
    private var reloj: Timer?

    /// Agrega a la máquina un virtio-console con el puerto com.redhat.spice.0, unido a dos tubos.
    func conectar(_ contexto: UInt32) throws {
        var entrada: [Int32] = [-1, -1]
        var salida: [Int32] = [-1, -1]
        guard pipe(&entrada) == 0, pipe(&salida) == 0 else {
            throw FallaMotor.opcion("No pude crear los tubos del portapapeles.")
        }
        let consola = krun_add_virtio_console_multiport(contexto)
        try revisar(consola < 0 ? consola : 0, "krun_add_virtio_console_multiport")
        // libkrun lee de entrada[0] (lo que va hacia Linux) y escribe en salida[1] (lo que viene de Linux).
        try revisar(krun_add_console_port_inout(contexto, UInt32(consola), Portapapeles.nombrePuerto, entrada[0], salida[1]),
                    "krun_add_console_port_inout")
        haciaLinux = entrada[1]
        desdeLinux = salida[0]
    }

    /// Empieza a escuchar a Linux y a vigilar el portapapeles de la Mac. Se llama en el hilo principal.
    func arrancar() {
        guard desdeLinux >= 0 else { return }
        cuentaVista = NSPasteboard.general.changeCount
        let descriptor = desdeLinux
        let hilo = Thread { [weak self] in
            self?.escuchar(descriptor)
        }
        hilo.name = "portapapeles"
        hilo.start()
        reloj = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.revisarMac()
        }
    }

    // MARK: - De Linux a la Mac

    /// Lee los trozos que manda Linux y arma los mensajes (uno puede venir en varios trozos).
    private func escuchar(_ descriptor: Int32) {
        var pendiente = Data()
        var mensaje = Data()
        var esperado = 0
        var buffer = [UInt8](repeating: 0, count: 16384)
        while true {
            let capacidad = buffer.count
            let leidos = read(descriptor, &buffer, capacidad)
            if leidos < 0 && errno == EINTR { continue }
            guard leidos > 0 else { return }
            pendiente.append(contentsOf: buffer[0..<leidos])
            while pendiente.count >= Portapapeles.encabezadoTrozo {
                let tamano = Int(Portapapeles.u32(pendiente, 4))
                guard pendiente.count >= Portapapeles.encabezadoTrozo + tamano else { break }
                let inicio = pendiente.startIndex + Portapapeles.encabezadoTrozo
                let trozo = Data(pendiente[inicio..<(inicio + tamano)])
                pendiente.removeSubrange(pendiente.startIndex..<(inicio + tamano))
                if esperado == 0 {
                    guard trozo.count >= Portapapeles.encabezadoMensaje else { continue }
                    let tamanoDatos = Int(Portapapeles.u32(trozo, 16))
                    guard tamanoDatos <= Portapapeles.maximoTexto + 64 else {
                        Registro.escribir("Portapapeles: un mensaje de \(tamanoDatos) bytes, demasiado grande; lo salto.")
                        continue
                    }
                    esperado = Portapapeles.encabezadoMensaje + tamanoDatos
                    mensaje = Data()
                }
                mensaje.append(trozo)
                if mensaje.count >= esperado {
                    let completo = mensaje.prefix(esperado)
                    let tipo = Portapapeles.u32(completo, 4)
                    let datos = Data(completo.dropFirst(Portapapeles.encabezadoMensaje))
                    esperado = 0
                    mensaje = Data()
                    DispatchQueue.main.async { [weak self] in
                        self?.recibir(tipo, datos)
                    }
                }
            }
        }
    }

    private func recibir(_ tipo: UInt32, _ datos: Data) {
        switch tipo {
        case Mensaje.capacidades:
            guard datos.count >= 8 else { return }
            let pide = Portapapeles.u32(datos, 0) != 0
            let capacidades = Portapapeles.u32(datos, 4)
            if pide {
                enviarCapacidades(pedir: false)
            }
            let antes = conectado
            conectado = capacidades & Portapapeles.porDemanda != 0
            if conectado && !antes {
                Registro.escribir("Portapapeles: spice-vdagent de Linux conectado.")
                // Lo que ya estaba copiado en la Mac queda listo para pegarse en Linux.
                cuentaVista = -1
                revisarMac()
            }
        case Mensaje.tomar:
            // Linux copió algo: si es texto, se pide enseguida.
            guard conectado else { return }
            var tipos: [UInt32] = []
            var posicion = 0
            while posicion + 4 <= datos.count {
                tipos.append(Portapapeles.u32(datos, posicion))
                posicion += 4
            }
            if tipos.contains(Portapapeles.textoUTF8) {
                enviar(Mensaje.pedir, Portapapeles.bytes(Portapapeles.textoUTF8))
            }
        case Mensaje.portapapeles:
            guard datos.count >= 4, Portapapeles.u32(datos, 0) == Portapapeles.textoUTF8 else { return }
            let texto = String(decoding: datos.dropFirst(4), as: UTF8.self)
            guard !texto.isEmpty else { return }
            let tablero = NSPasteboard.general
            tablero.clearContents()
            tablero.setString(texto, forType: .string)
            cuentaPropia = tablero.changeCount
            cuentaVista = cuentaPropia
            textoMac = texto
        case Mensaje.pedir:
            // Linux quiere pegar lo de la Mac.
            guard datos.count >= 4 else { return }
            let pedido = Portapapeles.u32(datos, 0)
            var respuesta = Portapapeles.bytes(pedido)
            if pedido == Portapapeles.textoUTF8, let texto = textoMac {
                respuesta.append(Data(texto.utf8))
            }
            enviar(Mensaje.portapapeles, respuesta)
        default:
            // Soltar (Linux ya no tiene nada copiado) y lo demás no cambian nada aquí.
            break
        }
    }

    // MARK: - De la Mac a Linux

    /// Si el portapapeles de la Mac cambió (y no fue por Linux), se le avisa a Linux que hay texto nuevo.
    private func revisarMac() {
        guard conectado else { return }
        let tablero = NSPasteboard.general
        let cuenta = tablero.changeCount
        guard cuenta != cuentaVista else { return }
        cuentaVista = cuenta
        guard cuenta != cuentaPropia else { return }
        if let texto = tablero.string(forType: .string), !texto.isEmpty, texto.utf8.count <= Portapapeles.maximoTexto {
            textoMac = texto
            enviar(Mensaje.tomar, Portapapeles.bytes(Portapapeles.textoUTF8))
        } else if textoMac != nil {
            textoMac = nil
            enviar(Mensaje.soltar, Data())
        }
    }

    private func enviarCapacidades(pedir: Bool) {
        var datos = Portapapeles.bytes(pedir ? 1 : 0)
        datos.append(Portapapeles.bytes(Portapapeles.porDemanda))
        enviar(Mensaje.capacidades, datos)
    }

    /// Arma el mensaje (encabezado y datos) y lo manda en trozos de 1 KB, cada uno con su encabezado.
    private func enviar(_ tipo: UInt32, _ datos: Data) {
        guard haciaLinux >= 0 else { return }
        var mensaje = Portapapeles.bytes(1)                 // protocolo
        mensaje.append(Portapapeles.bytes(tipo))
        mensaje.append(Data(count: 8))                      // opaco
        mensaje.append(Portapapeles.bytes(UInt32(datos.count)))
        mensaje.append(datos)
        var salida = Data()
        var posicion = 0
        while posicion < mensaje.count {
            let tamano = min(Portapapeles.maximoTrozo, mensaje.count - posicion)
            salida.append(Portapapeles.bytes(Portapapeles.puertoCliente))
            salida.append(Portapapeles.bytes(UInt32(tamano)))
            salida.append(mensaje[(mensaje.startIndex + posicion)..<(mensaje.startIndex + posicion + tamano)])
            posicion += tamano
        }
        let descriptor = haciaLinux
        let paquete = salida
        cola.async {
            var escrito = 0
            while escrito < paquete.count {
                let resultado = paquete.withUnsafeBytes { espacio in
                    write(descriptor, espacio.baseAddress! + escrito, paquete.count - escrito)
                }
                if resultado < 0 && errno == EINTR { continue }
                guard resultado > 0 else {
                    Registro.escribir("Portapapeles: no pude escribirle a Linux (\(String(cString: strerror(errno)))).")
                    return
                }
                escrito += resultado
            }
        }
    }

    // MARK: - Números en little endian

    private static func u32(_ datos: Data, _ posicion: Int) -> UInt32 {
        let inicio = datos.startIndex + posicion
        var valor: UInt32 = 0
        for indice in 0..<4 {
            valor |= UInt32(datos[inicio + indice]) << (8 * indice)
        }
        return valor
    }

    private static func bytes(_ valor: UInt32) -> Data {
        Data([UInt8(valor & 0xFF), UInt8((valor >> 8) & 0xFF), UInt8((valor >> 16) & 0xFF), UInt8((valor >> 24) & 0xFF)])
    }
}

import CKrun
import Darwin
import Foundation

/// Los códigos con los que termina el motor. La app los lee para saber qué pasó.
enum Codigos {
    /// Linux se apagó.
    static let apagado: Int32 = 0
    /// Alguien forzó el apagado desde la ventana del motor.
    static let forzado: Int32 = 3
    /// Linux se reinició: la app vuelve a lanzar el motor.
    static let reinicio: Int32 = 7
    /// Las opciones no sirven.
    static let opciones: Int32 = 64
    /// libkrun no pudo armar o arrancar la máquina.
    static let falla: Int32 = 70
    /// Otro motor está usando el disco de esta cápsula.
    static let ocupada: Int32 = 75
}

enum FallaMotor: Error, CustomStringConvertible {
    case libkrun(String, Int32)
    case opcion(String)

    var description: String {
        switch self {
        case .libkrun(let llamada, let codigo):
            let detalle = codigo < 0 ? String(cString: strerror(-codigo)) : "código \(codigo)"
            return "\(llamada) falló: \(detalle) (\(codigo))"
        case .opcion(let texto):
            return texto
        }
    }
}

/// Las líneas del motor van a la salida de errores, que la app guarda en ~/Library/Logs/Andromeda Capsule.
enum Registro {
    private static let formato: DateFormatter = {
        let formato = DateFormatter()
        formato.dateFormat = "HH:mm:ss"
        return formato
    }()

    static func escribir(_ texto: String) {
        let linea = "[motor \(formato.string(from: Date()))] \(texto)\n"
        FileHandle.standardError.write(linea.data(using: .utf8) ?? Data())
    }
}

/// Idioma de los textos de la ventana: el mismo que tiene la app.
enum Idioma {
    static var ingles = false
}

func t(_ espanol: String, _ ingles: String) -> String {
    Idioma.ingles ? ingles : espanol
}

func revisar(_ resultado: Int32, _ llamada: String) throws {
    if resultado < 0 {
        throw FallaMotor.libkrun(llamada, resultado)
    }
}

/// Lo que la app le pide al motor.
struct Opciones {
    var disco = ""
    var firmware = ""
    var cpus = 2
    var memoriaMB = 4096
    var ancho = 1920
    var alto = 1080
    var nombre = "Linux"
    var consola: String?
    var candado = ""
    var detallado = false
    /// La carpeta de la Mac que Linux ve con la etiqueta «compartida» (la misma que con el motor de Apple).
    var compartida: String?
    var compartidaSoloLectura = false
    /// La esclusa de la cápsula, con la etiqueta «esclusa»: lo que se suelta en la ventana se copia ahí.
    var esclusa: String?
    /// Red con gvproxy (DHCP y DNS; Linux recibe 192.168.127.2).
    var red = false
    /// Copiar y pegar texto con la Mac, por el agente SPICE de Linux.
    var portapapeles = false

    static func leer(_ argumentos: [String]) throws -> Opciones {
        var opciones = Opciones()
        var indice = 0
        func valor() throws -> String {
            indice += 1
            guard indice < argumentos.count else {
                throw FallaMotor.opcion("Falta el valor de \(argumentos[indice - 1]).")
            }
            return argumentos[indice]
        }
        func entero(_ nombre: String) throws -> Int {
            let texto = try valor()
            guard let numero = Int(texto) else { throw FallaMotor.opcion("\(nombre) no es un número: \(texto)") }
            return numero
        }
        while indice < argumentos.count {
            switch argumentos[indice] {
            case "--disco": opciones.disco = try valor()
            case "--firmware": opciones.firmware = try valor()
            case "--cpus": opciones.cpus = try entero("--cpus")
            case "--memoria": opciones.memoriaMB = try entero("--memoria")
            case "--ancho": opciones.ancho = try entero("--ancho")
            case "--alto": opciones.alto = try entero("--alto")
            case "--nombre": opciones.nombre = try valor()
            case "--consola": opciones.consola = try valor()
            case "--candado": opciones.candado = try valor()
            case "--idioma": Idioma.ingles = try valor() == "en"
            case "--detallado": opciones.detallado = true
            case "--compartida": opciones.compartida = try valor()
            case "--compartida-solo-lectura": opciones.compartidaSoloLectura = true
            case "--esclusa": opciones.esclusa = try valor()
            case "--red": opciones.red = true
            case "--portapapeles": opciones.portapapeles = true
            default: throw FallaMotor.opcion("No conozco la opción \(argumentos[indice]).")
            }
            indice += 1
        }

        guard !opciones.disco.isEmpty, FileManager.default.fileExists(atPath: opciones.disco) else {
            throw FallaMotor.opcion("No encuentro el disco: \(opciones.disco)")
        }
        if opciones.firmware.isEmpty {
            opciones.firmware = Bundle.main.url(forResource: "KRUN_EFI.silent", withExtension: "fd")?.path ?? ""
        }
        guard FileManager.default.fileExists(atPath: opciones.firmware) else {
            throw FallaMotor.opcion("No encuentro el firmware EFI del motor.")
        }
        if opciones.candado.isEmpty {
            opciones.candado = (opciones.disco as NSString).deletingLastPathComponent + "/motor.candado"
        }
        // Una carpeta que ya no está (un disco desconectado, por ejemplo) no impide arrancar: solo no se comparte.
        if let compartida = opciones.compartida, !Opciones.esCarpeta(compartida) {
            Registro.escribir("No encuentro la carpeta compartida \(compartida): Linux no la verá esta vez.")
            opciones.compartida = nil
        }
        if let esclusa = opciones.esclusa, !Opciones.esCarpeta(esclusa) {
            Registro.escribir("No encuentro la esclusa \(esclusa): Linux no la verá esta vez.")
            opciones.esclusa = nil
        }
        guard (1...255).contains(opciones.cpus) else { throw FallaMotor.opcion("--cpus va de 1 a 255.") }
        // libkrun reserva el resto del espacio de direcciones (64 GB menos 2) para la memoria de video.
        guard (512...61440).contains(opciones.memoriaMB) else { throw FallaMotor.opcion("--memoria va de 512 a 61440 MB.") }
        guard (320...8192).contains(opciones.ancho), (200...8192).contains(opciones.alto) else {
            throw FallaMotor.opcion("La resolución \(opciones.ancho)×\(opciones.alto) no sirve.")
        }
        return opciones
    }

    static func esCarpeta(_ ruta: String) -> Bool {
        var carpeta: ObjCBool = false
        return FileManager.default.fileExists(atPath: ruta, isDirectory: &carpeta) && carpeta.boolValue
    }
}

/// La red de la cápsula: gvproxy (de gvisor-tap-vsock), que viaja junto al motor, hace de enrutador con DHCP y DNS
/// y sale a internet por la red de la Mac. libkrun le habla por un socket unixgram, igual que vfkit y krunkit.
enum Red {
    /// La dirección física que gvproxy le reserva a 192.168.127.2. Cada cápsula tiene su propio gvproxy, así que no
    /// chocan entre ellas.
    static let mac: [UInt8] = [0x5a, 0x94, 0xef, 0xe4, 0x0c, 0xee]
    private static var proceso: Process?
    private static var socketActual = ""

    static var ejecutable: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/gvproxy")
    }

    /// El socket y el archivo con el PID de gvproxy, en la carpeta temporal y con el PID del motor: si el motor se
    /// cierra de golpe, la app los encuentra con ese número y cierra el gvproxy que quedó solo.
    static func rutas(_ pidMotor: Int32) -> (socket: String, pid: String) {
        let base = (NSTemporaryDirectory() as NSString).appendingPathComponent("acg-\(pidMotor)-red")
        return (base + ".sock", base + ".pid")
    }

    /// Arranca gvproxy y espera su socket (unos segundos como mucho). Devuelve la ruta del socket.
    static func arrancar() throws -> String {
        guard FileManager.default.isExecutableFile(atPath: ejecutable.path) else {
            throw FallaMotor.opcion("Falta gvproxy dentro del motor.")
        }
        let rutas = rutas(getpid())
        unlink(rutas.socket)
        let gvproxy = Process()
        gvproxy.executableURL = ejecutable
        gvproxy.arguments = ["-listen-vfkit", "unixgram://" + rutas.socket, "-ssh-port", "-1", "-pid-file", rutas.pid]
        gvproxy.standardInput = FileHandle.nullDevice
        gvproxy.standardOutput = FileHandle.standardError
        gvproxy.standardError = FileHandle.standardError
        try gvproxy.run()
        proceso = gvproxy
        socketActual = rutas.socket
        // libkrun termina el proceso con exit() cuando Linux se apaga: entonces se cierra gvproxy.
        _ = atexit { Red.detener() }
        for _ in 0..<100 {
            if FileManager.default.fileExists(atPath: rutas.socket) {
                Registro.escribir("Red lista: gvproxy \(gvproxy.processIdentifier).")
                return rutas.socket
            }
            if !gvproxy.isRunning { break }
            usleep(50_000)
        }
        detener()
        throw FallaMotor.opcion("gvproxy no abrió su socket de red.")
    }

    static func detener() {
        if let proceso, proceso.isRunning {
            proceso.terminate()
            // gvproxy borra su socket y su archivo con el PID al salir: se le da un momento (un segundo como mucho).
            var espera = 0
            while proceso.isRunning && espera < 20 {
                usleep(50_000)
                espera += 1
            }
        }
        proceso = nil
        // Lo que haya quedado.
        if !socketActual.isEmpty {
            unlink(socketActual)
        }
        unlink(rutas(getpid()).pid)
        // El otro extremo, el que libkrun abre en la carpeta temporal con el PID del motor.
        unlink((NSTemporaryDirectory() as NSString).appendingPathComponent("krun-net-\(getpid())-0.sock"))
    }
}

/// Lo que se suelta en la ventana del motor: se copia a la esclusa de la cápsula, abierto para el usuario de Linux
/// (que tiene otro número de usuario), con «nombre 2», «nombre 3»… si ya existe.
enum Cargamento {
    static func copiar(_ urls: [URL], a carpeta: URL) {
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            for origen in urls {
                let destino = nombreLibre(origen.lastPathComponent, en: carpeta)
                do {
                    try fm.copyItem(at: origen, to: destino)
                    abrirPermisos(destino)
                    Registro.escribir("Esclusa: llegó «\(destino.lastPathComponent)».")
                } catch {
                    Registro.escribir("Esclusa: no pude copiar «\(origen.lastPathComponent)»: \(error.localizedDescription)")
                }
            }
        }
    }

    private static func nombreLibre(_ nombre: String, en carpeta: URL) -> URL {
        let fm = FileManager.default
        var candidato = carpeta.appendingPathComponent(nombre)
        let completo = nombre as NSString
        var numero = 2
        while fm.fileExists(atPath: candidato.path) {
            let base = completo.deletingPathExtension
            let tipo = completo.pathExtension
            candidato = carpeta.appendingPathComponent(tipo.isEmpty ? "\(base) \(numero)" : "\(base) \(numero).\(tipo)")
            numero += 1
        }
        return candidato
    }

    private static func abrirPermisos(_ url: URL) {
        let fm = FileManager.default
        func abrir(_ ruta: String) {
            guard let atributos = try? fm.attributesOfItem(atPath: ruta),
                  let tipo = atributos[.type] as? FileAttributeType,
                  let permisos = atributos[.posixPermissions] as? NSNumber else { return }
            if tipo == .typeDirectory {
                try? fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: ruta)
            } else if tipo == .typeRegular {
                try? fm.setAttributes([.posixPermissions: permisos.intValue | 0o666], ofItemAtPath: ruta)
            }
        }
        abrir(url.path)
        guard let recorrido = fm.enumerator(atPath: url.path) else { return }
        for case let relativa as String in recorrido {
            abrir(url.appendingPathComponent(relativa).path)
        }
    }
}

/// Un candado sobre el disco de la cápsula: mientras el motor lo tenga, la app no lanza la misma cápsula con el
/// motor de Apple (dos máquinas escribiendo el mismo disco lo dañarían). Se suelta solo cuando el proceso termina.
enum CandadoDisco {
    private static var descriptor: Int32 = -1

    static func tomar(_ ruta: String) -> Bool {
        let abierto = open(ruta, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard abierto >= 0 else {
            Registro.escribir("No pude abrir el candado \(ruta): \(String(cString: strerror(errno)))")
            return false
        }
        guard flock(abierto, LOCK_EX | LOCK_NB) == 0 else {
            close(abierto)
            return false
        }
        descriptor = abierto
        _ = ftruncate(abierto, 0)
        let texto = "motor-gpu \(getpid())\n"
        _ = texto.withCString { write(abierto, $0, strlen($0)) }
        return true
    }
}

/// La máquina virtual con libkrun: firmware EFI, disco, GPU con Venus, pantalla, teclado y tableta.
final class Maquina {
    let opciones: Opciones
    let video = SalidaVideo()
    let teclado = DispositivoEntrada.teclado()
    let tableta = DispositivoEntrada.tableta()
    private var contexto: UInt32 = 0
    private var apagado: Int32 = -1

    init(opciones: Opciones) {
        self.opciones = opciones
    }

    /// Si Linux puede recibir la orden de apagarse solo (como el botón de encendido de una PC).
    var puedePedirApagado: Bool { apagado >= 0 }

    func configurar() throws {
        Maquina.subirLimiteDeArchivos()
        let nivel = opciones.detallado ? KRUN_LOG_LEVEL_INFO : KRUN_LOG_LEVEL_WARN
        _ = krun_init_log(KRUN_LOG_TARGET_DEFAULT, UInt32(nivel), UInt32(KRUN_LOG_STYLE_NEVER), 0)

        let id = krun_create_ctx()
        try revisar(id, "krun_create_ctx")
        contexto = UInt32(id)
        try revisar(krun_set_firmware(contexto, opciones.firmware), "krun_set_firmware")
        try revisar(krun_set_vm_config(contexto, UInt8(opciones.cpus), UInt32(opciones.memoriaMB)), "krun_set_vm_config")

        // GPU: solo Venus (Vulkan), sin el OpenGL de virgl. El resto del espacio de direcciones es memoria de video.
        try revisar(krun_set_gpu_options2(contexto, ANDROMEDA_VIRGL_VENUS | ANDROMEDA_VIRGL_NO_VIRGL, memoriaDeVideo()),
                    "krun_set_gpu_options2")
        try revisar(krun_add_display(contexto, UInt32(opciones.ancho), UInt32(opciones.alto)), "krun_add_display")
        try video.conectar(contexto)

        guard krun_has_feature(UInt64(KRUN_FEATURE_INPUT)) == 1 else {
            throw FallaMotor.opcion("Este libkrun se compiló sin teclado ni ratón (INPUT).")
        }
        try teclado.conectar(contexto)
        try tableta.conectar(contexto)

        try revisar(krun_add_disk2(contexto, "andromeda", opciones.disco, ANDROMEDA_DISCO_RAW, false), "krun_add_disk2")

        // Carpetas con las mismas etiquetas que el motor de Apple: lo que Linux ya monta (la esclusa en fstab, el
        // comando de la carpeta compartida) sirve igual con los dos motores.
        if let compartida = opciones.compartida {
            try revisar(krun_add_virtiofs3(contexto, "compartida", compartida, 0, opciones.compartidaSoloLectura),
                        "krun_add_virtiofs3 (compartida)")
        }
        if let esclusa = opciones.esclusa {
            try revisar(krun_add_virtiofs3(contexto, "esclusa", esclusa, 0, false), "krun_add_virtiofs3 (esclusa)")
        }
        // Sin red Linux arranca igual: el motivo queda en el registro.
        var conRed = false
        if opciones.red {
            do {
                let socket = try Red.arrancar()
                var mac = Red.mac
                let resultado = krun_add_net_unixgram(contexto, socket, -1, &mac, ANDROMEDA_RED_RASGOS, ANDROMEDA_RED_VFKIT)
                if resultado == 0 {
                    conRed = true
                } else {
                    Red.detener()
                    Registro.escribir("Linux arranca sin red: \(FallaMotor.libkrun("krun_add_net_unixgram", resultado))")
                }
            } catch {
                Registro.escribir("Linux arranca sin red: \(error)")
            }
        }
        // El portapapeles: un puerto com.redhat.spice.0, como el del motor de Apple. Si falla, Linux arranca sin él.
        if opciones.portapapeles {
            do {
                try Portapapeles.compartido.conectar(contexto)
            } catch {
                Registro.escribir("Linux arranca sin portapapeles: \(error)")
            }
        }
        try revisar(krun_disable_implicit_vsock(contexto), "krun_disable_implicit_vsock")
        if let consola = opciones.consola {
            try revisar(krun_set_console_output(contexto, consola), "krun_set_console_output")
        }
        try revisar(krun_set_reset_exit_code(contexto, UInt8(Codigos.reinicio)), "krun_set_reset_exit_code")

        let descriptor = krun_get_shutdown_eventfd(contexto)
        if descriptor >= 0 {
            apagado = descriptor
        } else {
            Registro.escribir("Sin orden de apagado: \(FallaMotor.libkrun("krun_get_shutdown_eventfd", descriptor))")
        }
        Registro.escribir("Máquina lista: \(opciones.cpus) CPU, \(opciones.memoriaMB) MB, \(opciones.ancho)×\(opciones.alto), disco \(opciones.disco)"
                          + (conRed ? ", red" : "") + (opciones.portapapeles ? ", portapapeles" : "")
                          + (opciones.compartida != nil ? ", carpeta compartida" : "")
                          + (opciones.esclusa != nil ? ", esclusa" : ""))
    }

    /// Arranca la máquina en su propio hilo. Si todo sale bien, ese hilo no regresa: libkrun termina el proceso
    /// cuando Linux se apaga. Si falla antes de arrancar, avisa en el hilo principal.
    func arrancar(alFallar: @escaping (Int32) -> Void) {
        let contexto = self.contexto
        let hilo = Thread {
            let resultado = krun_start_enter(contexto)
            DispatchQueue.main.async {
                alFallar(resultado)
            }
        }
        hilo.name = "libkrun"
        hilo.stackSize = 16 << 20
        hilo.start()
    }

    /// Le pide a Linux que se apague solo. Devuelve false si no hay cómo pedírselo.
    func pedirApagado() -> Bool {
        guard apagado >= 0 else { return false }
        var uno: UInt64 = 1
        return write(apagado, &uno, MemoryLayout<UInt64>.size) == MemoryLayout<UInt64>.size
    }

    /// Como krunkit: la RAM más la memoria de video caben en 64 GB menos 2 (el límite de direcciones de la M1),
    /// y la memoria de video no pasa de la RAM de la Mac.
    private func memoriaDeVideo() -> UInt64 {
        let redondeadaMB = UInt64(opciones.memoriaMB / 1024 + 1) * 1024
        let libreMB = 63488 - min(redondeadaMB, 63488)
        return min(libreMB * 1024 * 1024, ProcessInfo.processInfo.physicalMemory)
    }

    /// virglrenderer usa varios descriptores por cada bloque de memoria que Linux comparte con la GPU, y una app
    /// abierta desde Finder empieza con un límite de 256.
    private static func subirLimiteDeArchivos() {
        var limite = rlimit()
        var porProceso: Int32 = 0
        var tamano = MemoryLayout<Int32>.size
        guard getrlimit(RLIMIT_NOFILE, &limite) == 0,
              sysctlbyname("kern.maxfilesperproc", &porProceso, &tamano, nil, 0) == 0, porProceso > 0 else { return }
        let deseado = min(limite.rlim_max, rlim_t(porProceso))
        guard limite.rlim_cur < deseado else { return }
        limite.rlim_cur = deseado
        _ = setrlimit(RLIMIT_NOFILE, &limite)
    }
}

/// La prueba rápida que corre la compilación de GitHub (sus Mac no pueden arrancar máquinas virtuales): revisa
/// que el motor y todas sus bibliotecas carguen, que libkrun traiga lo que hace falta y que el firmware esté.
enum Comprobacion {
    static func ejecutar() -> Int32 {
        var bien = true
        print("Motor GPU de Andromeda Capsule \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")")
        let rasgos: [(String, Int32)] = [
            ("GPU", KRUN_FEATURE_GPU), ("discos", KRUN_FEATURE_BLK), ("red", KRUN_FEATURE_NET), ("teclado y ratón", KRUN_FEATURE_INPUT),
        ]
        for (nombre, rasgo) in rasgos {
            let resultado = krun_has_feature(UInt64(rasgo))
            print("  \(nombre): \(resultado == 1 ? "sí" : "NO (\(resultado))")")
            if resultado != 1 { bien = false }
        }
        let contexto = krun_create_ctx()
        print("  contexto de libkrun: \(contexto >= 0 ? "sí" : "NO (\(contexto))")")
        if contexto >= 0 {
            // Carpetas y red: libkrun acepta las dos carpetas y la tarjeta de red, y gvproxy abre su socket.
            let id = UInt32(contexto)
            let carpeta = NSTemporaryDirectory()
            let compartida = krun_add_virtiofs3(id, "compartida", carpeta, 0, true)
            let esclusa = krun_add_virtiofs3(id, "esclusa", carpeta, 0, false)
            print("  carpetas compartidas (virtiofs): \(compartida == 0 && esclusa == 0 ? "sí" : "NO (\(compartida), \(esclusa))")")
            if compartida != 0 || esclusa != 0 { bien = false }
            do {
                let socket = try Red.arrancar()
                var mac = Red.mac
                let red = krun_add_net_unixgram(id, socket, -1, &mac, ANDROMEDA_RED_RASGOS, ANDROMEDA_RED_VFKIT)
                print("  red con gvproxy: \(red == 0 ? "sí" : "NO (\(red))")")
                if red != 0 { bien = false }
            } catch {
                print("  red con gvproxy: NO (\(error))")
                bien = false
            }
            Red.detener()
            // El portapapeles: una consola con un puerto con nombre, unida a dos tubos.
            var entrada: [Int32] = [-1, -1]
            var salida: [Int32] = [-1, -1]
            if pipe(&entrada) == 0, pipe(&salida) == 0 {
                let consola = krun_add_virtio_console_multiport(id)
                let puerto = consola >= 0
                    ? krun_add_console_port_inout(id, UInt32(consola), Portapapeles.nombrePuerto, entrada[0], salida[1])
                    : consola
                print("  portapapeles (puerto \(Portapapeles.nombrePuerto)): \(puerto == 0 ? "sí" : "NO (\(puerto))")")
                if puerto != 0 { bien = false }
                for descriptor in entrada + salida { close(descriptor) }
            } else {
                print("  portapapeles: NO (sin tubos)")
                bien = false
            }
            _ = krun_free_ctx(id)
        } else {
            bien = false
        }
        let firmware = Bundle.main.url(forResource: "KRUN_EFI.silent", withExtension: "fd")
        let tamanoFirmware = firmware.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int } ?? 0
        print("  firmware EFI: \(tamanoFirmware > 0 ? "sí (\(tamanoFirmware) bytes)" : "NO")")
        if tamanoFirmware == 0 { bien = false }
        print(bien ? "Todo en orden." : "Algo falta.")
        return bien ? 0 : 1
    }
}

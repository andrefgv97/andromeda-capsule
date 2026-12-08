import SwiftUI
import AppKit

/// Hoja para preparar una cápsula nueva o cambiar los ajustes de una existente.
struct FormularioCapsula: View {
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var ajustes: Ajustes
    @Environment(\.dismiss) private var cerrar
    @ObservedObject private var qemu = MotorQEMU.compartido
    @ObservedObject private var gpu = MotorGPU.compartido
    let original: ConfigCapsula?
    @State private var borrador: ConfigCapsula
    /// Lo que está escrito en el campo del disco; el borrador solo lo toma cuando es un tamaño válido.
    @State private var textoDisco: String
    /// Dónde se guardará la cápsula nueva; nil es la carpeta de la app, en esta Mac.
    @State private var destino: URL? = nil

    static let resoluciones = ["1280×800", "1440×900", "1920×1080", "1920×1200", "2560×1440", "2560×1600"]

    init(original: ConfigCapsula?) {
        self.original = original
        let inicial = original ?? ConfigCapsula.borrador()
        _borrador = State(initialValue: inicial)
        _textoDisco = State(initialValue: String(inicial.discoGB))
    }

    private var esNueva: Bool { original == nil }

    private var windows: Bool { borrador.esWindows }

    /// Windows 11 pide al menos 64 GB de disco; Linux se conforma con menos.
    private var discoMinimo: Int { windows ? ConfigCapsula.discoMinimoWindowsGB : Limites.discoMinimoGB }

    private var nombreValido: Bool {
        !borrador.nombre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// El campo del disco tiene un número entero dentro del rango permitido.
    private var discoValido: Bool {
        guard esNueva else { return true }
        guard let gb = Int(textoDisco) else { return false }
        return (discoMinimo...Limites.discoMaximoGB).contains(gb)
    }

    private var suspendida: Bool {
        guard let original = original else { return false }
        return FileManager.default.fileExists(atPath: Rutas.estado(original.id).path)
    }

    /// Lo más alto que puede medir la lista de ajustes sin que la hoja se salga de la pantalla.
    private var altoMaximoLista: CGFloat {
        let pantalla = NSScreen.main?.visibleFrame.height ?? 900
        return max(360, pantalla - 260)
    }

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                ParcheMision(nombre: borrador.nombre.isEmpty ? "Andromeda" : borrador.nombre, tamano: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Rotulo(texto: esNueva ? a.t("Nueva misión", "New mission") : a.t("Ajustes de misión", "Mission settings"))
                    Text(esNueva ? a.t("Prepara la cápsula", "Prepare the capsule") : borrador.nombre)
                        .font(tema.titulo(30))
                        .foregroundStyle(tema.texto)
                        .lineLimit(1)
                }
            }

            // Si la lista cabe en la pantalla se muestra completa; si no, se puede recorrer.
            ViewThatFits(in: .vertical) {
                lista
                ScrollView {
                    lista
                }
            }
            .frame(maxHeight: altoMaximoLista)

            if suspendida {
                Text(a.t("Esta cápsula está suspendida. Si cambias CPU, RAM, ISO, carpeta, pantalla, sonido o portapapeles, el estado guardado se descarta y arrancará desde cero.",
                         "This capsule is suspended. Changing CPU, RAM, ISO, folder, display, sound or clipboard discards the saved state and it will boot fresh."))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.peligro)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                Spacer()
                Button(a.t("Cancelar", "Cancel")) { cerrar() }
                    .buttonStyle(EstiloBotonConsola(tono: .normal))
                    .keyboardShortcut(.cancelAction)
                Button(esNueva ? a.t("Crear cápsula", "Create capsule") : a.t("Guardar cambios", "Save changes")) {
                    guardar()
                }
                .buttonStyle(EstiloBotonConsola(tono: .principal))
                .keyboardShortcut(.defaultAction)
                .disabled(!nombreValido || (esNueva && (revisionDestino.error != nil || !discoValido)))
            }
        }
        .padding(26)
        .frame(width: 660)
        .background(
            ZStack {
                tema.fondo
                tema.panel.opacity(0.92)
                LinearGradient(
                    colors: [Color.white.opacity(tema.oscuro ? 0.07 : 0.30), Color.black.opacity(tema.oscuro ? 0.20 : 0.04)],
                    startPoint: .top, endPoint: .bottom)
                TexturaGrano(opacidad: tema.oscuro ? 0.14 : 0.08)
            }
        )
        .preferredColorScheme(tema.oscuro ? .dark : .light)
        .tint(tema.acento)
    }

    // MARK: - La lista de ajustes

    @ViewBuilder
    private var lista: some View {
        let a = ajustes
        let tema = a.tema
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 14) {
            // Sistema y motor van juntos arriba (en un grupo, para no pasar de diez filas en el Grid).
            Group {
                if esNueva && qemu.visible {
                    GridRow {
                        etiqueta(a.t("Sistema", "System"))
                        VStack(alignment: .leading, spacing: 6) {
                            Picker(a.t("Sistema", "System"), selection: sistema) {
                                ForEach(Sistema.allCases, id: \.self) { opcion in
                                    Text(opcion.nombre).tag(opcion)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 260)
                            if windows {
                                Text(borrador.esWindowsARM
                                     ? a.t("Windows 11 para ARM corre con QEMU, en su propia ventana (experimental). La app descarga QEMU la primera vez.",
                                           "Windows 11 for ARM runs on QEMU, in its own window (experimental). The app downloads QEMU the first time.")
                                     : a.t("Windows 11 corre con QEMU, en su propia ventana. La app descarga QEMU la primera vez.",
                                           "Windows 11 runs on QEMU, in its own window. The app downloads QEMU the first time."))
                                    .font(.system(size: 12))
                                    .foregroundStyle(tema.textoSuave)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                } else if windows {
                    GridRow {
                        etiqueta(a.t("Sistema", "System"))
                        Text(a.t("Windows 11 · con QEMU", "Windows 11 · on QEMU"))
                            .foregroundStyle(tema.textoSuave)
                    }
                }
                if !windows && gpu.visible {
                    filaMotor
                }
            }
            GridRow {
                etiqueta(a.t("Nombre", "Name"))
                TextField(windows ? a.t("Por ejemplo: Windows de trabajo", "For example: Work Windows")
                                  : a.t("Por ejemplo: Ubuntu de pruebas", "For example: Test Ubuntu"),
                          text: $borrador.nombre)
                    .textFieldStyle(.roundedBorder)
            }
            GridRow {
                etiqueta(a.t("Procesadores", "Processors"))
                filaProcesadores
            }
            GridRow {
                etiqueta("RAM")
                HStack(spacing: 10) {
                    Slider(value: memoriaGB, in: Double(memoriaMinimaGB)...Double(memoriaMaximaGB), step: 1)
                    Text(Formato.memoria(borrador.memoriaMB))
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(tema.texto)
                        .frame(width: 64, alignment: .trailing)
                }
            }
            GridRow {
                etiqueta(a.t("Disco", "Disk"))
                VStack(alignment: .leading, spacing: 8) {
                    if esNueva {
                        filaDisco
                    } else {
                        Text(textoDiscoExistente)
                            .foregroundStyle(tema.textoSuave)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if windows {
                        filaSuspenderWindows
                    }
                }
            }
            GridRow {
                etiqueta(a.t("Dónde se guarda", "Stored on"))
                if esNueva {
                    filaDestino
                } else {
                    Text(biblioteca.descripcionLugar(borrador.id, a))
                        .foregroundStyle(tema.textoSuave)
                        .lineLimit(1)
                }
            }
            GridRow {
                etiqueta("ISO")
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(nombreISO)
                            .foregroundStyle(tema.texto)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Button(a.t("Elegir…", "Choose…")) {
                            if let ruta = Elegir.iso(a) { borrador.rutaISO = ruta }
                        }
                        if borrador.rutaISO != nil {
                            Button(a.t("Quitar", "Remove")) { borrador.rutaISO = nil }
                        }
                    }
                    Text(pistaArquitectura)
                        .font(.system(size: 12))
                        .foregroundStyle(tema.textoSuave)
                        .fixedSize(horizontal: false, vertical: true)
                    if !windows && borrador.rutaISO == nil {
                        DescargaAndromedaLinux(capsula: borrador.id, destacado: false) { iso in
                            borrador.rutaISO = iso.path
                        }
                        .padding(.top, 4)
                    }
                    if windows {
                        Link(a.t("Abrir la página de descarga de Microsoft", "Open Microsoft's download page"),
                             destination: ListaPrevuelo.descarga(borrador))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(tema.acento)
                    }
                }
            }
            filaCarpeta
            GridRow {
                etiqueta(a.t("Pantalla", "Display"))
                VStack(alignment: .leading, spacing: 4) {
                    Picker(a.t("Pantalla", "Display"), selection: resolucion) {
                        ForEach(FormularioCapsula.resoluciones, id: \.self) { valor in
                            Text(valor).tag(valor)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 160)
                    if windows {
                        Text(borrador.esWindowsARM
                             ? a.t("Windows para ARM usa la pantalla del firmware UEFI (a baja resolución) y esta no se aplica. Para más resolución, pulsa Esc al arrancar y ve a Device Manager → OVMF Platform Configuration.",
                                   "Windows for ARM uses the UEFI firmware's display (at a low resolution) and this one doesn't apply. For a higher resolution, press Esc at startup and go to Device Manager → OVMF Platform Configuration.")
                             : a.t("Windows arranca con esta resolución. Para cambiarla desde Windows, instala dentro los controladores virtio (virtio-win).",
                                   "Windows starts at this resolution. To change it from Windows, install the virtio drivers (virtio-win) inside it."))
                            .font(.system(size: 12))
                            .foregroundStyle(tema.textoSuave)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Toggle(a.t("Ajustar la resolución al tamaño de la ventana", "Match the resolution to the window size"),
                               isOn: pantallaAdaptable)
                            .toggleStyle(EstiloPalanca())
                            .help(a.t("Encendida, Linux cambia de resolución con la ventana y con la pantalla completa. Apágala si se ve diminuto o va lento: usará la resolución de arriba, ampliada.",
                                      "On, Linux changes resolution with the window and with full screen. Turn it off if it looks tiny or runs slowly: it will use the resolution above, scaled up."))
                    }
                }
            }
            GridRow {
                etiqueta(a.t("Integración", "Integration"))
                VStack(alignment: .leading, spacing: 2) {
                    if windows {
                        Toggle(a.t("Sonido de Windows en las bocinas del Mac", "Windows sound on the Mac's speakers"), isOn: $borrador.audio)
                            .toggleStyle(EstiloPalanca())
                        Toggle(a.t("Copiar y pegar texto entre Mac y Windows", "Copy and paste text between Mac and Windows"), isOn: $borrador.portapapeles)
                            .toggleStyle(EstiloPalanca())
                    } else {
                        Toggle(a.t("Sonido de Linux en las bocinas del Mac", "Linux sound on the Mac's speakers"), isOn: $borrador.audio)
                            .toggleStyle(EstiloPalanca())
                        Toggle(a.t("Copiar y pegar entre Mac y Linux", "Copy and paste between Mac and Linux"), isOn: $borrador.portapapeles)
                            .toggleStyle(EstiloPalanca())
                        Toggle(a.t("Mandar a Linux los atajos del sistema", "Send system shortcuts to Linux"), isOn: $borrador.atajosDelSistema)
                            .toggleStyle(EstiloPalanca())
                    }
                }
            }
        }
    }

    /// Con qué motor arranca «Lanzar» esta cápsula de Linux (solo en Mac con Apple Silicon, donde está el motor GPU).
    private var filaMotor: some View {
        let a = ajustes
        let tema = a.tema
        return GridRow {
            etiqueta(a.t("Motor", "Engine"))
            VStack(alignment: .leading, spacing: 6) {
                Picker(a.t("Motor", "Engine"), selection: motorElegido) {
                    Text("Apple").tag(MotorCapsula.apple)
                    Text(a.t("GPU · experimental", "GPU · experimental")).tag(MotorCapsula.gpu)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 300)
                Text(borrador.prefiereMotorGPU
                     ? a.t("Lanzar abre la cápsula con libkrun, en su propia ventana, con red, portapapeles, carpeta compartida y esclusa. Antes de la primera vez, usa «Preparar Linux». Por ahora no tiene sonido.",
                           "Launch opens the capsule with libkrun, in its own window, with network, clipboard, shared folder and airlock. Before the first time, use “Prepare Linux”. For now it has no sound.")
                     : a.t("Lanzar usa el motor de Apple, en esta ventana, con red, sonido, carpeta compartida y esclusa.",
                           "Launch uses Apple's engine, in this window, with network, sound, shared folder and airlock."))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var motorElegido: Binding<MotorCapsula> {
        Binding(
            get: { borrador.motorReal },
            set: { valor in borrador.motor = valor })
    }

    /// La carpeta de la Mac que Linux ve (Windows todavía no tiene).
    private var filaCarpeta: some View {
        let a = ajustes
        let tema = a.tema
        return GridRow {
            etiqueta(a.t("Carpeta compartida", "Shared folder"))
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(borrador.rutaCompartida ?? a.t("Ninguna", "None"))
                        .foregroundStyle(tema.texto)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Button(a.t("Elegir…", "Choose…")) {
                        if let ruta = Elegir.carpeta(a) { borrador.rutaCompartida = ruta }
                    }
                    if borrador.rutaCompartida != nil {
                        Button(a.t("Quitar", "Remove")) { borrador.rutaCompartida = nil }
                    }
                }
                if windows {
                    Text(a.t("Windows la conecta por la red, con «Compartir archivos» de macOS. La lista de prevuelo te dice cómo encenderlo.",
                             "Windows connects to it over the network, with macOS File Sharing. The pre-flight checklist shows you how to turn it on."))
                        .font(.system(size: 12))
                        .foregroundStyle(tema.textoSuave)
                        .fixedSize(horizontal: false, vertical: true)
                } else if borrador.rutaCompartida != nil {
                    Toggle(a.t("Solo lectura para Linux", "Read-only for Linux"), isOn: $borrador.compartidaSoloLectura)
                        .toggleStyle(EstiloPalanca())
                    AvisoCarpetaAmplia(ruta: borrador.rutaCompartida, soloLectura: borrador.compartidaSoloLectura)
                }
            }
        }
    }

    private func etiqueta(_ texto: String) -> some View {
        Text(texto)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(ajustes.tema.textoSuave)
            .gridColumnAlignment(.trailing)
    }

    // MARK: - Procesadores

    /// En un Mac Intel, macOS cuenta dos hilos por cada núcleo: se dicen las dos cifras para no dar de más.
    private var filaProcesadores: some View {
        let a = ajustes
        let tema = a.tema
        let hilos = Limites.nucleos
        let fisicos = Limites.nucleosFisicos
        let texto = fisicos < hilos
            ? a.t("\(borrador.cpus) de \(hilos) hilos · \(fisicos) núcleos", "\(borrador.cpus) of \(hilos) threads · \(fisicos) cores")
            : a.t("\(borrador.cpus) de \(hilos) núcleos", "\(borrador.cpus) of \(hilos) cores")
        return VStack(alignment: .leading, spacing: 6) {
            Stepper(value: $borrador.cpus, in: min(windows ? 2 : 1, Limites.cpuMaximo)...Limites.cpuMaximo) {
                Text(texto)
                    .foregroundStyle(tema.texto)
            }
            if fisicos < hilos && borrador.cpus > fisicos {
                Text(a.t("Tu Mac tiene \(fisicos) núcleos y \(hilos) hilos. Con más de \(fisicos), la cápsula gana poco y le deja menos a macOS.",
                         "Your Mac has \(fisicos) cores and \(hilos) threads. Above \(fisicos), the capsule gains little and leaves less for macOS."))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Disco

    /// El tamaño del disco se escribe en GB, con la cantidad exacta; las flechas suben y bajan de uno en uno.
    /// Windows: disco SATA (se puede suspender) o NVMe. Solo al crearla: Windows no arranca si después cambia.
    @ViewBuilder
    private var filaSuspenderWindows: some View {
        let a = ajustes
        let tema = a.tema
        if borrador.esWindowsARM {
            Text(a.t("Disco NVMe. Windows para ARM todavía no se puede suspender.", "NVMe disk. Windows for ARM can't be suspended yet."))
                .font(.system(size: 12))
                .foregroundStyle(tema.textoSuave)
                .fixedSize(horizontal: false, vertical: true)
        } else if esNueva {
            Toggle(a.t("Poder suspender Windows", "Allow suspending Windows"), isOn: suspenderWindows)
                .toggleStyle(EstiloPalanca())
            Text(borrador.interfazDiscoReal == .sata
                 ? a.t("Disco SATA y reloj sin TSC invariante: así QEMU puede guardar la memoria de Windows. El disco va algo más lento que con NVMe. Se elige ahora: después no se puede cambiar.",
                       "SATA disk and a clock without invariant TSC: that's how QEMU can save Windows's memory. The disk is somewhat slower than NVMe. You choose now: it can't change later.")
                 : a.t("Disco NVMe, el más rápido, pero QEMU no puede guardar la memoria de Windows: no se podrá suspender. Se elige ahora: después no se puede cambiar.",
                       "NVMe disk, the fastest, but QEMU can't save Windows's memory: it can't be suspended. You choose now: it can't change later."))
                .font(.system(size: 12))
                .foregroundStyle(tema.textoSuave)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(borrador.interfazDiscoReal == .sata
                 ? a.t("Disco SATA: Windows se puede suspender.", "SATA disk: Windows can be suspended.")
                 : a.t("Disco NVMe: Windows no se puede suspender (se eligió al crearla).", "NVMe disk: Windows can't be suspended (chosen at creation)."))
                .font(.system(size: 12))
                .foregroundStyle(tema.textoSuave)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var suspenderWindows: Binding<Bool> {
        Binding(
            get: { borrador.interfazDiscoReal == .sata },
            set: { borrador.interfazDisco = $0 ? .sata : .nvme })
    }

    private var filaDisco: some View {
        let a = ajustes
        let tema = a.tema
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("", text: $textoDisco)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13, design: .monospaced))
                    .multilineTextAlignment(.trailing)
                    .frame(width: 74)
                    .accessibilityLabel(a.t("Tamaño del disco en gigabytes", "Disk size in gigabytes"))
                    .onChange(of: textoDisco) { _, nuevo in
                        alEscribirDisco(nuevo)
                    }
                Text("GB")
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(tema.texto)
                Stepper(a.t("Tamaño del disco", "Disk size"), value: discoConFlechas, in: discoMinimo...Limites.discoMaximoGB)
                    .labelsHidden()
                Text(a.t("Crece conforme lo llenas.", "Grows as you fill it."))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
            }
            if !discoValido {
                Text(a.t("Escribe un número entero entre \(discoMinimo) y \(Limites.discoMaximoGB)." + (windows ? " Windows 11 pide al menos \(discoMinimo) GB." : ""),
                         "Type a whole number between \(discoMinimo) and \(Limites.discoMaximoGB)." + (windows ? " Windows 11 needs at least \(discoMinimo) GB." : "")))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(tema.peligro)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Deja solo dígitos en el campo y pasa el tamaño al borrador cuando está dentro del rango.
    private func alEscribirDisco(_ texto: String) {
        let digitos = String(texto.filter { $0.isASCII && $0.isNumber }.prefix(5))
        if digitos != texto {
            textoDisco = digitos
            return
        }
        if let gb = Int(digitos), (discoMinimo...Limites.discoMaximoGB).contains(gb) {
            borrador.discoGB = gb
        }
    }

    private var discoConFlechas: Binding<Int> {
        Binding(
            get: { borrador.discoGB },
            set: { valor in
                let gb = min(max(valor, discoMinimo), Limites.discoMaximoGB)
                borrador.discoGB = gb
                textoDisco = String(gb)
            })
    }

    // MARK: - Dónde se guarda

    /// Revisa si la cápsula cabe y funciona bien donde se va a guardar.
    private var revisionDestino: RevisionDestino {
        RevisionDestino(carpeta: destino ?? Rutas.raiz, gb: borrador.discoGB, externo: destino != nil, a: ajustes)
    }

    private var filaDestino: some View {
        let a = ajustes
        let tema = a.tema
        let revision = revisionDestino
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tituloDestino(revision))
                        .foregroundStyle(tema.texto)
                        .lineLimit(1)
                    if let destino = destino {
                        Text(destino.path)
                            .font(.system(size: 11))
                            .foregroundStyle(tema.textoSuave)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 8)
                Button(a.t("Elegir disco…", "Choose disk…")) {
                    if let url = Elegir.destino(a) { destino = url }
                }
                if destino != nil {
                    Button(a.t("En esta Mac", "On this Mac")) { destino = nil }
                }
            }
            ForEach(revision.avisos, id: \.self) { aviso in
                Text(aviso)
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = revision.error {
                Text(error)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(tema.peligro)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func tituloDestino(_ revision: RevisionDestino) -> String {
        let a = ajustes
        let nombre: String
        if destino == nil {
            nombre = a.t("Esta Mac", "This Mac")
        } else {
            nombre = revision.volumen?.nombre ?? destino?.lastPathComponent ?? ""
        }
        guard let libres = revision.volumen?.libres else { return nombre }
        return nombre + " · " + a.t("\(Formato.bytes(libres)) libres", "\(Formato.bytes(libres)) free")
    }

    /// En una cápsula que ya existe: el tamaño máximo (que no se cambia) y lo que el disco ocupa hoy, que crece
    /// conforme se llena.
    private var textoDiscoExistente: String {
        let a = ajustes
        let maximo = borrador.discoGB
        let valores = try? Rutas.disco(borrador.id).resourceValues(forKeys: [.totalFileAllocatedSizeKey])
        // Una cápsula que nunca ha despegado no ocupa casi nada: ahí no se dice «ocupa cero KB».
        if let usados = valores?.totalFileAllocatedSize, usados >= 1_048_576 {
            let ocupa = Formato.bytes(Int64(usados))
            return a.t("Hasta \(maximo) GB. Hoy ocupa \(ocupa) en tu disco y crece conforme lo llenas; el máximo se elige al crearla.",
                       "Up to \(maximo) GB. It takes \(ocupa) on your disk today and grows as you fill it; the maximum is chosen at creation.")
        }
        return a.t("Hasta \(maximo) GB. Crece conforme lo llenas; el máximo se elige al crearla.",
                   "Up to \(maximo) GB. It grows as you fill it; the maximum is chosen at creation.")
    }

    // MARK: - ISO, memoria y pantalla

    private var nombreISO: String {
        guard let ruta = borrador.rutaISO else { return ajustes.t("Ninguna", "None") }
        return URL(fileURLWithPath: ruta).lastPathComponent
    }

    private var pistaArquitectura: String {
        if windows {
            return borrador.esWindowsARM
                ? ajustes.t("Tu Mac tiene Apple Silicon: usa la ISO de Windows 11 para dispositivos Arm64 que publica Microsoft (no la de x64).",
                            "Your Mac has Apple silicon: use the Windows 11 ISO for Arm64 devices that Microsoft publishes (not the x64 one).")
                : ajustes.t("Usa la ISO de Windows 11 para dispositivos x64 que publica Microsoft (no la de Arm64).",
                            "Use the Windows 11 ISO for x64 devices that Microsoft publishes (not the Arm64 one).")
        }
        #if arch(arm64)
        return ajustes.t(
            "Tu Mac tiene Apple Silicon: usa una ISO ARM64 (aarch64), como Andromeda Linux, Ubuntu Desktop para ARM o Fedora Workstation aarch64.",
            "Your Mac has Apple Silicon: use an ARM64 (aarch64) ISO, such as Andromeda Linux, Ubuntu Desktop for ARM or Fedora Workstation aarch64.")
        #else
        return ajustes.t(
            "Tu Mac es Intel: usa una ISO x86_64 (amd64), como Andromeda Linux, Ubuntu Desktop o Fedora Workstation.",
            "Your Mac is Intel: use an x86_64 (amd64) ISO, such as Andromeda Linux, Ubuntu Desktop or Fedora Workstation.")
        #endif
    }

    /// Windows 11 pide al menos 4 GB de RAM.
    private var memoriaMinimaGB: Int { windows ? ConfigCapsula.memoriaMinimaWindowsMB / 1024 : 2 }

    private var memoriaMaximaGB: Int { max(Limites.memoriaMaximaMB / 1024, memoriaMinimaGB + 1) }

    /// Al cambiar de sistema, el borrador toma los valores que le sirven a ese sistema.
    private var sistema: Binding<Sistema> {
        Binding(
            get: { borrador.sistemaReal },
            set: { nuevo in
                guard nuevo != borrador.sistemaReal else { return }
                borrador.cambiarSistema(nuevo)
                textoDisco = String(borrador.discoGB)
            })
    }

    private var memoriaGB: Binding<Double> {
        Binding(
            get: { Double(borrador.memoriaMB) / 1024 },
            set: { valor in borrador.memoriaMB = Int(valor.rounded()) * 1024 })
    }

    private var resolucion: Binding<String> {
        Binding(
            get: { "\(borrador.anchoPantalla)×\(borrador.altoPantalla)" },
            set: { valor in
                let partes = valor.split(separator: "×")
                if partes.count == 2, let ancho = Int(partes[0]), let alto = Int(partes[1]) {
                    borrador.anchoPantalla = ancho
                    borrador.altoPantalla = alto
                }
            })
    }

    private var pantallaAdaptable: Binding<Bool> {
        Binding(
            get: { borrador.adaptaPantalla },
            set: { valor in borrador.pantallaAdaptable = valor })
    }

    private func guardar() {
        var config = borrador
        config.nombre = config.nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !config.nombre.isEmpty else { return }
        if esNueva {
            guard discoValido else { return }
            biblioteca.crear(config, en: destino)
        } else {
            biblioteca.actualizar(config)
        }
        cerrar()
    }
}

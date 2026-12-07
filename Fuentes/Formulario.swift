import SwiftUI

/// Hoja para preparar una cápsula nueva o cambiar los ajustes de una existente.
struct FormularioCapsula: View {
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var ajustes: Ajustes
    @Environment(\.dismiss) private var cerrar
    let original: ConfigCapsula?
    @State private var borrador: ConfigCapsula
    /// Dónde se guardará la cápsula nueva; nil es la carpeta de la app, en esta Mac.
    @State private var destino: URL? = nil

    static let resoluciones = ["1280×800", "1440×900", "1920×1080", "1920×1200", "2560×1440", "2560×1600"]
    static let discos = [32, 64, 128, 256, 512]

    init(original: ConfigCapsula?) {
        self.original = original
        _borrador = State(initialValue: original ?? ConfigCapsula.borrador())
    }

    private var esNueva: Bool { original == nil }

    private var nombreValido: Bool {
        !borrador.nombre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var suspendida: Bool {
        guard let original = original else { return false }
        return FileManager.default.fileExists(atPath: Rutas.estado(original.id).path)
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

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 14) {
                GridRow {
                    etiqueta(a.t("Nombre", "Name"))
                    TextField(a.t("Por ejemplo: Ubuntu de pruebas", "For example: Test Ubuntu"), text: $borrador.nombre)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    etiqueta(a.t("Procesadores", "Processors"))
                    Stepper(value: $borrador.cpus, in: 1...Limites.cpuMaximo) {
                        Text(a.t("\(borrador.cpus) de \(Limites.nucleos)", "\(borrador.cpus) of \(Limites.nucleos)"))
                            .foregroundStyle(tema.texto)
                    }
                }
                GridRow {
                    etiqueta("RAM")
                    HStack(spacing: 10) {
                        Slider(value: memoriaGB, in: 2...Double(Limites.memoriaMaximaMB / 1024), step: 1)
                        Text(Formato.memoria(borrador.memoriaMB))
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(tema.texto)
                            .frame(width: 64, alignment: .trailing)
                    }
                }
                GridRow {
                    etiqueta(a.t("Disco", "Disk"))
                    if esNueva {
                        HStack(spacing: 10) {
                            Picker(a.t("Disco", "Disk"), selection: $borrador.discoGB) {
                                ForEach(FormularioCapsula.discos, id: \.self) { gb in
                                    Text("\(gb) GB").tag(gb)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 120)
                            Text(a.t("Crece conforme lo llenas.", "Grows as you fill it."))
                                .font(.system(size: 12))
                                .foregroundStyle(tema.textoSuave)
                        }
                    } else {
                        Text(a.t("\(borrador.discoGB) GB (se fija al crearla)", "\(borrador.discoGB) GB (fixed at creation)"))
                            .foregroundStyle(tema.textoSuave)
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
                    }
                }
                GridRow {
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
                        if borrador.rutaCompartida != nil {
                            Toggle(a.t("Solo lectura para Linux", "Read-only for Linux"), isOn: $borrador.compartidaSoloLectura)
                                .toggleStyle(EstiloPalanca())
                        }
                    }
                }
                GridRow {
                    etiqueta(a.t("Pantalla", "Display"))
                    Picker(a.t("Pantalla", "Display"), selection: resolucion) {
                        ForEach(FormularioCapsula.resoluciones, id: \.self) { valor in
                            Text(valor).tag(valor)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }
                GridRow {
                    etiqueta(a.t("Integración", "Integration"))
                    VStack(alignment: .leading, spacing: 2) {
                        Toggle(a.t("Sonido de Linux en las bocinas del Mac", "Linux sound on the Mac's speakers"), isOn: $borrador.audio)
                            .toggleStyle(EstiloPalanca())
                        Toggle(a.t("Copiar y pegar entre Mac y Linux", "Copy and paste between Mac and Linux"), isOn: $borrador.portapapeles)
                            .toggleStyle(EstiloPalanca())
                        Toggle(a.t("Mandar a Linux los atajos del sistema", "Send system shortcuts to Linux"), isOn: $borrador.atajosDelSistema)
                            .toggleStyle(EstiloPalanca())
                    }
                }
            }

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
                .disabled(!nombreValido || (esNueva && revisionDestino.error != nil))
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

    private func etiqueta(_ texto: String) -> some View {
        Text(texto)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(ajustes.tema.textoSuave)
            .gridColumnAlignment(.trailing)
    }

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

    private var nombreISO: String {
        guard let ruta = borrador.rutaISO else { return ajustes.t("Ninguna", "None") }
        return URL(fileURLWithPath: ruta).lastPathComponent
    }

    private var pistaArquitectura: String {
        #if arch(arm64)
        return ajustes.t(
            "Tu Mac tiene Apple Silicon: usa una ISO ARM64 (aarch64), como Ubuntu Desktop para ARM o Fedora Workstation aarch64.",
            "Your Mac has Apple Silicon: use an ARM64 (aarch64) ISO, such as Ubuntu Desktop for ARM or Fedora Workstation aarch64.")
        #else
        return ajustes.t(
            "Tu Mac es Intel: usa una ISO x86_64 (amd64), como Ubuntu Desktop o Fedora Workstation.",
            "Your Mac is Intel: use an x86_64 (amd64) ISO, such as Ubuntu Desktop or Fedora Workstation.")
        #endif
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

    private func guardar() {
        var config = borrador
        config.nombre = config.nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !config.nombre.isEmpty else { return }
        if esNueva {
            biblioteca.crear(config, en: destino)
        } else {
            biblioteca.actualizar(config)
        }
        cerrar()
    }
}

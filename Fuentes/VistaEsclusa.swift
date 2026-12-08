import SwiftUI
import AppKit

/// La bandeja de la esclusa de carga: recibe lo que sueltas desde la Mac y muestra lo que llega de Linux
/// (o de Windows, por la carpeta compartida).
struct ContenidoEsclusa: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject var esclusa: Esclusa
    @ObservedObject private var qemu = MotorQEMU.compartido
    /// Cuántas filas caben antes de que la lista se desplace.
    var altoLista: CGFloat = 132
    /// En la lista de prevuelo el título ya lo pone la sección.
    var conTitulo = true
    @State private var encima = false
    @State private var verComando = false
    @State private var confirmarVaciar = false

    init(control: ControladorCapsula, altoLista: CGFloat = 132, conTitulo: Bool = true) {
        _control = ObservedObject(wrappedValue: control)
        _esclusa = ObservedObject(wrappedValue: control.esclusa)
        self.altoLista = altoLista
        self.conTitulo = conTitulo
    }

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Compuerta(abierta: encima || esclusa.enviando > 0)
                    .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 3) {
                    if conTitulo {
                        Rotulo(texto: a.t("Esclusa de carga", "Cargo airlock"))
                    }
                    Text(textoEstado)
                        .font(.system(size: 12))
                        .foregroundStyle(tema.textoSuave)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if let falla = esclusa.falla {
                Text(falla)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(tema.peligro)
                    .fixedSize(horizontal: false, vertical: true)
                    .onTapGesture { esclusa.falla = nil }
            }
            if let aviso = esclusa.aviso {
                Text(aviso)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(tema.exito)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !esclusa.cargas.isEmpty {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(esclusa.cargas) { carga in
                            FilaCarga(carga: carga, esclusa: esclusa)
                        }
                    }
                }
                .frame(maxHeight: altoLista)
            }
            HStack(spacing: 8) {
                Button(a.t("Abrir", "Open")) {
                    esclusa.abrirCarpeta()
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
                .help(a.t("Abre la carpeta de la esclusa en el Finder.", "Opens the airlock folder in the Finder."))
                Button(a.t("Vaciar", "Empty")) {
                    confirmarVaciar = true
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
                .disabled(esclusa.cargas.isEmpty)
                .help(a.t("Manda a la Papelera todo lo que hay en la esclusa.", "Moves everything in the airlock to the Trash."))
            }
            // Windows la ve en cuanto conecta la carpeta compartida (net use): no hay comando aparte.
            if !windows {
                Button(verComando
                       ? a.t("Ocultar el comando", "Hide the command")
                       : a.t("Conectarla en Linux (una sola vez)…", "Connect it in Linux (just once)…")) {
                    verComando.toggle()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tema.acento)
                if verComando {
                    ComandoEsclusa()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .overlay {
            if encima {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(tema.exito, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                    .padding(-6)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let archivos = urls.filter { $0.isFileURL }
            guard !archivos.isEmpty else { return false }
            esclusa.enviar(archivos)
            return true
        } isTargeted: { dentro in
            encima = dentro
        }
        .confirmationDialog(a.t("¿Vaciar la esclusa?", "Empty the airlock?"), isPresented: $confirmarVaciar) {
            Button(a.t("Mandar todo a la Papelera", "Move everything to the Trash"), role: .destructive) {
                esclusa.vaciar()
            }
            Button(a.t("Cancelar", "Cancel"), role: .cancel) { }
        } message: {
            Text(windows
                 ? a.t("Lo que hay en la esclusa se va a la Papelera de tu Mac y deja de verse en Windows.",
                       "Everything in the airlock goes to your Mac's Trash and disappears from Windows.")
                 : a.t("Lo que hay en la esclusa se va a la Papelera de tu Mac y deja de verse en Linux.",
                       "Everything in the airlock goes to your Mac's Trash and disappears from Linux."))
        }
        .onAppear { esclusa.empezarAVigilar() }
        .onDisappear { esclusa.dejarDeVigilar() }
    }

    /// La esclusa de una cápsula de Windows (la carpeta Esclusa de la carpeta compartida).
    private var windows: Bool { control.config.esWindows }

    private var textoEstado: String {
        let a = ajustes
        if windows {
            let ruta = CarpetaWindows.unidad + "\\Esclusa"
            if esclusa.enviando > 0 {
                return a.t("Enviando a Windows…", "Sending to Windows…")
            }
            if !esclusa.cargas.isEmpty {
                return a.t("Arrastra de aquí al Finder lo que quieras sacar. Lo que guardes en \(ruta) en Windows llega a esta lista.",
                           "Drag whatever you want out from here to the Finder. Whatever you save in \(ruta) in Windows lands on this list.")
            }
            if qemu.activa(control.config.id) {
                return a.t("Suelta archivos aquí: llegan a \(ruta) en Windows (la carpeta Esclusa dentro de la compartida).",
                           "Drop files here: they land in \(ruta) in Windows (the Esclusa folder inside the shared one).")
            }
            return a.t("Suelta archivos aquí: estarán en \(ruta) cuando Windows conecte la carpeta compartida.",
                       "Drop files here: they'll be in \(ruta) once Windows connects the shared folder.")
        }
        if esclusa.enviando > 0 {
            return a.t("Enviando a Linux…", "Sending to Linux…")
        }
        if control.estaActiva && !control.esclusaConectada {
            return a.t("Esta misión siguió sin esclusa. Se conecta la próxima vez que la cápsula arranque desde cero.",
                       "This mission resumed without the airlock. It connects the next time the capsule boots fresh.")
        }
        if !esclusa.cargas.isEmpty {
            return a.t("Arrastra de aquí al Finder lo que quieras sacar. Lo que guardes en la carpeta Esclusa de Linux llega a esta lista.",
                       "Drag whatever you want out from here to the Finder. Whatever you save in the Esclusa folder in Linux lands on this list.")
        }
        if control.estaActiva {
            return a.t("Suelta archivos aquí o sobre la pantalla: llegan a la carpeta Esclusa de Linux.",
                       "Drop files here or on the screen: they land in the Esclusa folder in Linux.")
        }
        if MotorGPU.compartido.activa(control.config.id) {
            return a.t("Suelta archivos aquí o sobre la ventana del motor: llegan a la carpeta Esclusa de Linux.",
                       "Drop files here or on the engine window: they land in the Esclusa folder in Linux.")
        }
        return a.t("Suelta archivos aquí: estarán en la carpeta Esclusa de Linux cuando lances la cápsula.",
                   "Drop files here: they'll be in the Esclusa folder in Linux when you launch the capsule.")
    }
}

/// La esclusa como panel de consola, para la columna de la cápsula en órbita.
struct PanelEsclusa: View {
    @ObservedObject var control: ControladorCapsula

    var body: some View {
        ContenidoEsclusa(control: control, altoLista: 104)
            .panelConsola()
    }
}

/// Un archivo de la esclusa: se arrastra de aquí al Finder, al escritorio o a otra app de la Mac.
struct FilaCarga: View {
    @EnvironmentObject var ajustes: Ajustes
    let carga: Carga
    let esclusa: Esclusa

    var body: some View {
        let a = ajustes
        let tema = a.tema
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: carga.url.path))
                .resizable()
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(carga.nombre)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tema.texto)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(detalle)
                    .font(.system(size: 11))
                    .foregroundStyle(tema.textoSuave)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(tema.oscuro ? 0.30 : 0.06)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        .contentShape(Rectangle())
        .onDrag {
            NSItemProvider(object: carga.url as NSURL)
        }
        .help(a.t("Arrástralo al Finder, al escritorio o a otra app de tu Mac.", "Drag it to the Finder, the desktop or another Mac app."))
        .contextMenu {
            Button(a.t("Mostrar en Finder", "Show in Finder")) {
                esclusa.mostrarEnFinder(carga)
            }
            Button(a.t("Mandar a la Papelera", "Move to Trash")) {
                esclusa.quitar(carga)
            }
        }
    }

    private var detalle: String {
        let a = ajustes
        if carga.llegando {
            return a.t("Llegando…", "Arriving…")
        }
        let formato = DateFormatter()
        formato.locale = Locale(identifier: a.idioma == .es ? "es_MX" : "en_US")
        formato.dateFormat = "d MMM, HH:mm"
        let cuando = formato.string(from: carga.fecha)
        if carga.esCarpeta {
            return a.t("Carpeta", "Folder") + " · " + cuando
        }
        return Formato.bytes(carga.bytes) + " · " + cuando
    }
}

/// El comando que conecta la esclusa dentro de Linux. Se pega una sola vez.
struct ComandoEsclusa: View {
    @EnvironmentObject var ajustes: Ajustes
    @State private var copiado = false

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 6) {
            Text(a.t("Dentro de Linux, abre la Terminal y pega esto. Te pedirá tu contraseña de Linux. Después verás la carpeta Esclusa en tu carpeta personal.",
                     "Inside Linux, open the Terminal and paste this. It will ask for your Linux password. Then you'll see the Esclusa folder in your home folder."))
                .font(.system(size: 12))
                .foregroundStyle(tema.textoSuave)
                .fixedSize(horizontal: false, vertical: true)
            Text(Esclusa.comandoLinux)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(tema.lectura)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.45)))
            Button(copiado ? a.t("Copiado", "Copied") : a.t("Copiar comando", "Copy command")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(Esclusa.comandoLinux, forType: .string)
                copiado = true
            }
            .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
        }
    }
}

/// La compuerta de la esclusa: su volante gira y se enciende cuando hay carga entrando.
struct Compuerta: View {
    @EnvironmentObject var ajustes: Ajustes
    var abierta: Bool

    var body: some View {
        let tema = ajustes.tema
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0x56616A), Color(hex: 0x23292D), Color(hex: 0x14181A)],
                                     center: UnitPoint(x: 0.35, y: 0.28), startRadius: 0, endRadius: 34))
            TexturaGrano(opacidad: 0.18)
                .clipShape(Circle())
            Circle()
                .strokeBorder(Color.black.opacity(0.65), lineWidth: 1)
            Circle()
                .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.42), Color.black.opacity(0.45)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2)
                .padding(3)
            Volante()
                .stroke(abierta ? tema.exito : Color(hex: 0xC9D0D4),
                        style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                .padding(11)
                .rotationEffect(.degrees(abierta ? 135 : 0))
                .shadow(color: abierta ? tema.exito.opacity(0.75) : Color.black.opacity(0.5), radius: abierta ? 5 : 1, x: 0, y: abierta ? 0 : 1)
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.62), value: abierta)
        .accessibilityHidden(true)
    }
}

/// El volante de la compuerta: aro, tres rayos que llegan hasta el aro y cubo central.
struct Volante: Shape {
    func path(in rect: CGRect) -> Path {
        var trazo = Path()
        let centro = CGPoint(x: rect.midX, y: rect.midY)
        let radio = min(rect.width, rect.height) / 2
        trazo.addEllipse(in: CGRect(x: centro.x - radio, y: centro.y - radio, width: radio * 2, height: radio * 2))
        let cubo = radio * 0.24
        for indice in 0..<3 {
            let angulo = CGFloat(indice) * 2 * CGFloat.pi / 3 - CGFloat.pi / 2
            trazo.move(to: CGPoint(x: centro.x + cos(angulo) * cubo, y: centro.y + sin(angulo) * cubo))
            trazo.addLine(to: CGPoint(x: centro.x + cos(angulo) * radio, y: centro.y + sin(angulo) * radio))
        }
        trazo.addEllipse(in: CGRect(x: centro.x - cubo, y: centro.y - cubo, width: cubo * 2, height: cubo * 2))
        return trazo
    }
}

/// Aviso sobre la pantalla de la cápsula mientras arrastras archivos encima.
struct AvisoSoltar: View {
    @EnvironmentObject var ajustes: Ajustes

    var body: some View {
        let a = ajustes
        let tema = a.tema
        ZStack {
            Color.black.opacity(0.62)
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tema.exito, style: StrokeStyle(lineWidth: 3, dash: [12, 8]))
                .padding(14)
            VStack(spacing: 14) {
                Compuerta(abierta: true)
                    .frame(width: 96, height: 96)
                Text(a.t("Suelta para mandar a Linux", "Drop to send to Linux"))
                    .font(tema.titulo(30))
                    .foregroundStyle(Color.white)
                Text(a.t("Llega a la carpeta Esclusa", "It lands in the Esclusa folder"))
                    .font(.system(size: 15))
                    .foregroundStyle(Color.white.opacity(0.8))
            }
        }
        .allowsHitTesting(false)
    }
}

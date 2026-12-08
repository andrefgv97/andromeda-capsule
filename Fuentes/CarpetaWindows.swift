import SwiftUI
import AppKit

/// La carpeta compartida de una cápsula de Windows. QEMU no tiene carpetas compartidas que Windows entienda sin
/// programas extra, así que va por la red: la Mac la comparte con «Compartir archivos» de macOS (SMB) y Windows la
/// conecta como unidad de red. Dentro de la red de QEMU, la Mac es 10.0.2.2 (llega a la Mac misma, no a tu red).
final class CarpetaWindows: ObservableObject {
    static let compartida = CarpetaWindows()

    /// Cómo ve Windows a la Mac dentro de la red de QEMU.
    static let direccionMac = "10.0.2.2"
    /// La letra con la que aparece en Windows.
    static let unidad = "Z:"

    /// Si «Compartir archivos» está encendido en la Mac (alguien contesta en su puerto 445). nil: aún no se sabe.
    @Published private(set) var encendido: Bool?

    private var reloj: Timer?
    private var vigilantes = 0
    /// En la prueba automática se fija el estado, para las capturas.
    private var simulado: Bool?

    // MARK: - Vigilar «Compartir archivos»

    /// Mientras se ve la sección: se revisa cada pocos segundos, porque se enciende desde Ajustes del Sistema.
    func empezarAVigilar() {
        vigilantes += 1
        revisar()
        guard reloj == nil else { return }
        reloj = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.revisar()
        }
    }

    func dejarDeVigilar() {
        vigilantes = max(0, vigilantes - 1)
        guard vigilantes == 0 else { return }
        reloj?.invalidate()
        reloj = nil
    }

    func revisar() {
        if let simulado {
            if encendido != simulado { encendido = simulado }
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let escucha = CarpetaWindows.smbEscuchando()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.simulado == nil, self.encendido != escucha else { return }
                self.encendido = escucha
            }
        }
    }

    /// Solo para la prueba automática de GitHub.
    func simular(_ valor: Bool?) {
        simulado = valor
        encendido = valor
    }

    /// Con «Compartir archivos» encendido, macOS contesta en el puerto 445 (SMB) de la propia Mac. Apagado, nadie.
    static func smbEscuchando() -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var direccion = sockaddr_in()
        direccion.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        direccion.sin_family = sa_family_t(AF_INET)
        direccion.sin_port = in_port_t(445).bigEndian
        direccion.sin_addr.s_addr = inet_addr("127.0.0.1")
        let resultado = withUnsafePointer(to: &direccion) { puntero in
            puntero.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return resultado == 0
    }

    // MARK: - Lo que se escribe en Windows

    /// El nombre con el que macOS comparte una carpeta: el suyo, salvo que lo cambies en Ajustes del Sistema.
    static func nombreRecurso(_ ruta: String) -> String {
        URL(fileURLWithPath: ruta).lastPathComponent
    }

    /// La carpeta vista desde Windows: \\10.0.2.2\Nombre.
    static func direccion(_ ruta: String) -> String {
        "\\\\" + direccionMac + "\\" + nombreRecurso(ruta)
    }

    /// Se pega una vez en la Terminal de Windows: conecta la carpeta como la unidad Z: y la vuelve a conectar en
    /// cada arranque. Windows pide la contraseña de la Mac.
    static func comando(_ ruta: String) -> String {
        "net use \(unidad) \"\(direccion(ruta))\" /user:\(NSUserName()) /persistent:yes"
    }

    /// Ajustes del Sistema → General → Compartir.
    static func abrirAjustesCompartir() {
        for texto in ["x-apple.systempreferences:com.apple.Sharing-Settings.extension",
                      "x-apple.systempreferences:com.apple.preferences.sharing"] {
            if let url = URL(string: texto), NSWorkspace.shared.open(url) { return }
        }
    }
}

/// La carpeta compartida de una cápsula de Windows: cuál es, si la Mac la está compartiendo y cómo conectarla en
/// Windows. En tierra también se elige, se cambia o se deja de compartir.
struct CarpetaCompartidaWindows: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject private var carpeta = CarpetaWindows.compartida
    let ruta: String?
    /// En tierra: cambia la carpeta de la cápsula (nil = dejar de compartir). En órbita no se ofrece.
    var alCambiar: ((String?) -> Void)?
    @State private var copiado = false

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 10) {
            if let ruta {
                Text(ruta)
                    .font(.system(size: 13))
                    .foregroundStyle(tema.texto)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if AlcanceCompartido.de(ruta) != nil {
                    Text(a.t("Compartes una carpeta muy grande: Windows y las computadoras de tu red con tu contraseña la verían entera. Mejor elige una carpeta concreta.",
                             "You're sharing a very large folder: Windows and the computers on your network with your password would see all of it. Better pick a specific folder."))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(tema.peligro)
                        .fixedSize(horizontal: false, vertical: true)
                }
                estado
                pasos(ruta)
                comando(ruta)
                HStack(spacing: 8) {
                    Button(a.t("Abrir Compartir en Ajustes", "Open Sharing in Settings")) {
                        CarpetaWindows.abrirAjustesCompartir()
                    }
                    .buttonStyle(EstiloBotonConsola(tono: .normal))
                    .help(a.t("Ajustes del Sistema → General → Compartir.", "System Settings → General → Sharing."))
                    if let alCambiar {
                        Button(a.t("Cambiar carpeta…", "Change folder…")) {
                            if let nueva = Elegir.carpeta(a) { alCambiar(nueva) }
                        }
                        .buttonStyle(EstiloBotonConsola(tono: .normal))
                        Button(a.t("Dejar de compartir", "Stop sharing")) {
                            alCambiar(nil)
                        }
                        .buttonStyle(EstiloBotonConsola(tono: .normal))
                        .help(a.t("La cápsula la olvida. Para que la Mac deje de compartirla, quítala también en Ajustes → Compartir.",
                                  "The capsule forgets it. To stop the Mac from sharing it, also remove it in Settings → Sharing."))
                    }
                }
            } else {
                Text(a.t("Ninguna carpeta de tu Mac está a la vista de Windows. Windows la conecta por la red, con «Compartir archivos» de macOS.",
                         "No folder from your Mac is visible to Windows. Windows connects to it over the network, with macOS File Sharing."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                if let alCambiar {
                    Button(a.t("Compartir una carpeta…", "Share a folder…")) {
                        if let nueva = Elegir.carpeta(a) { alCambiar(nueva) }
                    }
                    .buttonStyle(EstiloBotonConsola(tono: .normal))
                }
            }
        }
        .onAppear { carpeta.empezarAVigilar() }
        .onDisappear { carpeta.dejarDeVigilar() }
    }

    /// El piloto de «Compartir archivos» en la Mac.
    private var estado: some View {
        let a = ajustes
        let tema = a.tema
        let encendido = carpeta.encendido == true
        let texto: String
        switch carpeta.encendido {
        case .some(true):
            texto = a.t("«Compartir archivos» está encendido en esta Mac.", "File Sharing is on on this Mac.")
        case .some(false):
            texto = a.t("«Compartir archivos» está apagado: Windows no puede llegar a la carpeta.",
                        "File Sharing is off: Windows can't reach the folder.")
        case .none:
            texto = a.t("Revisando «Compartir archivos»…", "Checking File Sharing…")
        }
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(encendido ? tema.exito : (carpeta.encendido == false ? tema.peligro : Color(hex: 0x3A4245)))
                .frame(width: 8, height: 8)
                .overlay(Circle().strokeBorder(Color.black.opacity(0.5), lineWidth: 1))
                .shadow(color: encendido ? tema.exito.opacity(0.8) : Color.clear, radius: 3)
            Text(texto)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(encendido ? tema.texto : tema.textoSuave)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Lo que se hace una sola vez en la Mac.
    private func pasos(_ ruta: String) -> some View {
        let a = ajustes
        let tema = a.tema
        let nombre = CarpetaWindows.nombreRecurso(ruta)
        let lista = [
            a.t("En Ajustes del Sistema → General → Compartir, enciende «Compartir archivos».",
                "In System Settings → General → Sharing, turn on File Sharing."),
            a.t("Pulsa ⓘ a su lado y, en Carpetas compartidas, agrega «\(nombre)» con +.",
                "Click ⓘ next to it and, under Shared Folders, add “\(nombre)” with +."),
            a.t("En «Opciones…», marca tu cuenta (\(NSUserName())) en «Compartir archivos de Windows». Te pide la contraseña de tu Mac.",
                "In “Options…”, check your account (\(NSUserName())) under Windows File Sharing. It asks for your Mac's password."),
        ]
        let encendido = carpeta.encendido == true
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(lista.enumerated()), id: \.offset) { indice, texto in
                let hecho = indice == 0 && encendido
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(hecho ? "✓" : "\(indice + 1).")
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(hecho ? tema.exito : tema.acento)
                        .frame(minWidth: 14, alignment: .leading)
                    Text(texto)
                        .font(.system(size: 12))
                        .foregroundStyle(tema.textoSuave.opacity(hecho ? 0.6 : 1))
                        .strikethrough(hecho, color: tema.textoSuave.opacity(0.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Lo que se pega una sola vez en la Terminal de Windows.
    private func comando(_ ruta: String) -> some View {
        let a = ajustes
        let tema = a.tema
        let comando = CarpetaWindows.comando(ruta)
        return VStack(alignment: .leading, spacing: 6) {
            Text(a.t("Después, en Windows, abre la Terminal y pega esto. Te pide la contraseña de tu Mac y la carpeta aparece como la unidad \(CarpetaWindows.unidad) (también se abre escribiendo \(CarpetaWindows.direccion(ruta)) en el Explorador).",
                     "Then, in Windows, open the Terminal and paste this. It asks for your Mac's password and the folder shows up as drive \(CarpetaWindows.unidad) (you can also open it by typing \(CarpetaWindows.direccion(ruta)) in File Explorer)."))
                .font(.system(size: 12))
                .foregroundStyle(tema.textoSuave)
                .fixedSize(horizontal: false, vertical: true)
            Text(comando)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(tema.lectura)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.45)))
            Button(copiado ? a.t("Copiado", "Copied") : a.t("Copiar comando", "Copy command")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(comando, forType: .string)
                copiado = true
            }
            .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
        }
        .onChange(of: comando) { _, _ in copiado = false }
    }
}

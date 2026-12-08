import SwiftUI

/// Grano fino para que ninguna superficie se vea plana.
enum Textura {
    static let grano: CGImage? = {
        let lado = 160
        var bytes = [UInt8](repeating: 0, count: lado * lado * 4)
        var azar = Azar(97)
        for i in 0..<(lado * lado) {
            let valor = UInt8(truncatingIfNeeded: azar.entero() % 256)
            bytes[i * 4] = valor
            bytes[i * 4 + 1] = valor
            bytes[i * 4 + 2] = valor
            bytes[i * 4 + 3] = 255
        }
        guard let proveedor = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: lado, height: lado, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: lado * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: proveedor, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()
}

struct TexturaGrano: View {
    var opacidad: Double

    var body: some View {
        if let imagen = Textura.grano {
            Image(decorative: imagen, scale: 1)
                .resizable(resizingMode: .tile)
                .opacity(opacidad)
                .blendMode(.overlay)
                .allowsHitTesting(false)
        }
    }
}

/// Panel de consola: lámina pintada con grano, bisel y tornillos en los temas de metal.
struct PanelConsola: ViewModifier {
    @EnvironmentObject var ajustes: Ajustes
    var radio: CGFloat = 14
    var relleno: CGFloat = 16

    func body(content: Content) -> some View {
        let tema = ajustes.tema
        let forma = RoundedRectangle(cornerRadius: radio, style: .continuous)
        let opacidad = ajustes.opacidadPaneles
        return content
            .padding(relleno)
            .background {
                ZStack {
                    if opacidad < 0.98 {
                        forma.fill(.ultraThinMaterial)
                    }
                    forma.fill(tema.panel.opacity(opacidad))
                    forma.fill(LinearGradient(
                        colors: [Color.white.opacity(tema.oscuro ? 0.07 : 0.35), Color.black.opacity(tema.oscuro ? 0.18 : 0.04)],
                        startPoint: .top, endPoint: .bottom))
                    TexturaGrano(opacidad: tema.oscuro ? 0.10 : 0.06)
                        .clipShape(forma)
                    forma.strokeBorder(LinearGradient(
                        colors: [Color.white.opacity(tema.oscuro ? 0.28 : 0.9), Color.black.opacity(tema.oscuro ? 0.45 : 0.12)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.2)
                    if tema.metal {
                        Tornillos(radio: radio)
                    }
                }
            }
            .shadow(color: Color.black.opacity(tema.oscuro ? 0.45 : 0.12), radius: 10, x: 0, y: 6)
    }
}

extension View {
    func panelConsola(radio: CGFloat = 14, relleno: CGFloat = 16) -> some View {
        modifier(PanelConsola(radio: radio, relleno: relleno))
    }

    /// Un recuadro hundido para notas dentro de un panel (ver NotaConsola).
    func notaConsola() -> some View {
        modifier(NotaConsola())
    }
}

/// Recuadro hundido para notas dentro de un panel: oscuro en los temas oscuros y claro en los claros, para que el
/// texto se lea en los dos, con grano y un filo grabado (sombra arriba, luz abajo) para que no se vea plano.
struct NotaConsola: ViewModifier {
    @EnvironmentObject var ajustes: Ajustes

    func body(content: Content) -> some View {
        let tema = ajustes.tema
        let forma = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return content
            .padding(12)
            .background(
                ZStack {
                    forma.fill(tema.oscuro ? Color.black.opacity(0.24) : Color.white.opacity(0.55))
                    TexturaGrano(opacidad: tema.oscuro ? 0.08 : 0.05)
                        .clipShape(forma)
                    forma.strokeBorder(LinearGradient(
                        colors: [Color.black.opacity(tema.oscuro ? 0.40 : 0.12), Color.white.opacity(tema.oscuro ? 0.08 : 0.75)],
                        startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
            )
    }
}

struct Tornillos: View {
    var radio: CGFloat

    var body: some View {
        GeometryReader { geo in
            let margen = max(9, radio * 0.6)
            let puntos = [
                CGPoint(x: margen, y: margen),
                CGPoint(x: geo.size.width - margen, y: margen),
                CGPoint(x: margen, y: geo.size.height - margen),
                CGPoint(x: geo.size.width - margen, y: geo.size.height - margen)
            ]
            ForEach(0..<4, id: \.self) { i in
                Tornillo(angulo: Double(i) * 47 + 12)
                    .frame(width: 9, height: 9)
                    .position(puntos[i])
            }
        }
        .allowsHitTesting(false)
    }
}

struct Tornillo: View {
    var angulo: Double

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0xE6E9EB), Color(hex: 0x868D91), Color(hex: 0x4F565A)],
                                     center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 6))
            Circle()
                .strokeBorder(Color.black.opacity(0.5), lineWidth: 0.8)
            Capsule()
                .fill(Color.black.opacity(0.6))
                .frame(width: 6.5, height: 1.4)
                .rotationEffect(.degrees(angulo))
        }
        .shadow(color: Color.black.opacity(0.5), radius: 0.8, x: 0, y: 0.6)
    }
}

/// Rótulo grabado, como las etiquetas de una consola.
struct Rotulo: View {
    @EnvironmentObject var ajustes: Ajustes
    let texto: String
    var tamano: CGFloat = 11

    var body: some View {
        let tema = ajustes.tema
        Text(texto)
            .textCase(.uppercase)
            .font(tema.rotulo(tamano))
            .tracking(1.6)
            .foregroundStyle(tema.grabado.opacity(0.9))
            .shadow(color: Color.black.opacity(tema.oscuro ? 0.55 : 0.12), radius: 0, x: 0, y: 1)
    }
}

/// Lectura de telemetría: número de fósforo sobre vidrio oscuro.
struct Lectura: View {
    @EnvironmentObject var ajustes: Ajustes
    let etiqueta: String
    let valor: String

    var body: some View {
        let tema = ajustes.tema
        VStack(alignment: .leading, spacing: 4) {
            Rotulo(texto: etiqueta)
            Text(valor)
                .font(.system(size: 18, weight: .semibold, design: .monospaced))
                .foregroundStyle(tema.lectura)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .shadow(color: tema.lectura.opacity(0.45), radius: 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}

/// Marco de monitor alrededor de la pantalla de la cápsula.
/// A pantalla completa se queda sin marco, pero con la misma estructura, para que la pantalla no se vuelva a crear.
struct MarcoMonitor<Contenido: View>: View {
    var sinMarco = false
    let contenido: Contenido

    init(sinMarco: Bool = false, @ViewBuilder contenido: () -> Contenido) {
        self.sinMarco = sinMarco
        self.contenido = contenido()
    }

    var body: some View {
        contenido
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: sinMarco ? 0 : 10, style: .continuous))
            .padding(sinMarco ? 0 : 10)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: 0x30363A), Color(hex: 0x15181A)], startPoint: .top, endPoint: .bottom))
                    .overlay(TexturaGrano(opacidad: 0.12).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                    .opacity(sinMarco ? 0 : 1)
            )
            .shadow(color: Color.black.opacity(sinMarco ? 0 : 0.5), radius: 14, x: 0, y: 8)
    }
}

/// Aviso cuando la carpeta compartida deja a la vista de Linux todo el disco de la Mac o toda la carpeta personal.
struct AvisoCarpetaAmplia: View {
    @EnvironmentObject var ajustes: Ajustes
    let ruta: String?
    let soloLectura: Bool

    var body: some View {
        if let alcance = AlcanceCompartido.de(ruta) {
            Text(texto(alcance))
                .font(.system(size: 12, weight: soloLectura ? .regular : .medium))
                .foregroundStyle(soloLectura ? ajustes.tema.textoSuave : ajustes.tema.peligro)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func texto(_ alcance: AlcanceCompartido) -> String {
        let a = ajustes
        let que: String
        switch alcance {
        case .disco:
            que = a.t("todo el disco de tu Mac", "your Mac's whole disk")
        case .personal:
            que = a.t("toda tu carpeta personal", "your whole home folder")
        }
        if soloLectura {
            return a.t("Linux podrá leer \(que). Mejor comparte solo la carpeta que necesites.",
                       "Linux will be able to read \(que). It's better to share only the folder you need.")
        }
        return a.t("Compartes \(que) y Linux puede cambiarlo: un programa dentro de la cápsula podría modificar o borrar tus archivos. Elige una carpeta concreta o activa «Solo lectura para Linux».",
                   "You're sharing \(que) and Linux can change it: a program inside the capsule could modify or delete your files. Pick a specific folder or turn on “Read-only for Linux”.")
    }
}

/// Aviso mientras se copian discos o se importan cápsulas.
struct AvisoTrabajando: View {
    @EnvironmentObject var ajustes: Ajustes
    let mensaje: String

    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)
            Text(mensaje)
                .font(.system(size: 14))
                .foregroundStyle(ajustes.tema.texto)
        }
        .panelConsola(relleno: 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 30)
    }
}

/// La marca de la app: un módulo de mando con escudo térmico, ventanilla y sonda de acoplamiento.
struct IconoCapsula: View {
    var body: some View {
        Canvas { ctx, tam in
            let s = min(tam.width, tam.height)
            let ox = (tam.width - s) / 2
            let oy = (tam.height - s) / 2
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: ox + x * s, y: oy + y * s)
            }
            func izquierda(_ y: CGFloat) -> CGFloat { 0.42 - 0.30 * (y - 0.16) / 0.54 }
            func derecha(_ y: CGFloat) -> CGFloat { 0.58 + 0.30 * (y - 0.16) / 0.54 }

            // Sonda de acoplamiento: se mete en la punta del cono para que quede unida.
            var sonda = Path()
            sonda.addRect(CGRect(x: ox + 0.475 * s, y: oy + 0.07 * s, width: 0.05 * s, height: 0.10 * s))
            ctx.fill(sonda, with: .color(Color(hex: 0x9AA3A8)))
            ctx.fill(Path(ellipseIn: CGRect(x: ox + 0.475 * s, y: oy + 0.045 * s, width: 0.05 * s, height: 0.05 * s)),
                     with: .color(Color(hex: 0xD7DCDF)))

            var cono = Path()
            cono.move(to: p(0.42, 0.16))
            cono.addLine(to: p(0.58, 0.16))
            cono.addLine(to: p(0.88, 0.70))
            cono.addLine(to: p(0.12, 0.70))
            cono.closeSubpath()
            ctx.fill(cono, with: .linearGradient(
                Gradient(colors: [Color(hex: 0xF4F6F7), Color(hex: 0xB3BBC0), Color(hex: 0x59626A)]),
                startPoint: p(0.15, 0.4), endPoint: p(0.85, 0.4)))

            var juntas = Path()
            for y in [CGFloat(0.36), CGFloat(0.55)] {
                juntas.move(to: p(izquierda(y), y))
                juntas.addLine(to: p(derecha(y), y))
            }
            ctx.stroke(juntas, with: .color(Color.black.opacity(0.22)), lineWidth: max(0.6, s * 0.012))

            var ventanilla = Path()
            ventanilla.move(to: p(0.33, 0.44))
            ventanilla.addLine(to: p(0.41, 0.42))
            ventanilla.addLine(to: p(0.42, 0.50))
            ventanilla.addLine(to: p(0.33, 0.52))
            ventanilla.closeSubpath()
            ctx.fill(ventanilla, with: .linearGradient(
                Gradient(colors: [Color(hex: 0x5FB4E6), Color(hex: 0x0E2A45)]),
                startPoint: p(0.33, 0.42), endPoint: p(0.42, 0.52)))

            var propulsor = Path()
            propulsor.addRect(CGRect(x: ox + (derecha(0.47) - 0.07) * s, y: oy + 0.465 * s, width: 0.04 * s, height: 0.05 * s))
            ctx.fill(propulsor, with: .color(Color(hex: 0x3E464C)))

            // Escudo térmico: comparte el borde inferior del cono.
            var escudo = Path()
            escudo.move(to: p(0.12, 0.70))
            escudo.addQuadCurve(to: p(0.88, 0.70), control: p(0.5, 0.90))
            escudo.closeSubpath()
            ctx.fill(escudo, with: .linearGradient(
                Gradient(colors: [Color(hex: 0xD39A55), Color(hex: 0x6E4421)]),
                startPoint: p(0.5, 0.70), endPoint: p(0.5, 0.82)))

            ctx.stroke(cono, with: .color(Color.black.opacity(0.35)), lineWidth: max(0.6, s * 0.012))
            ctx.stroke(escudo, with: .color(Color.black.opacity(0.35)), lineWidth: max(0.6, s * 0.012))
        }
        .accessibilityHidden(true)
    }
}

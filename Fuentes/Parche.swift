import SwiftUI

/// Colores de hilo de un parche de misión.
struct PaletaParche {
    let hilo: Color
    let banda: Color
    let campoClaro: Color
    let campoOscuro: Color
    let planetaClaro: Color
    let planetaOscuro: Color
}

/// Parche bordado de cada misión: borde de hilo, banda con el nombre y un planeta con su órbita.
/// Los colores salen del nombre, así que cada cápsula tiene el suyo.
struct ParcheMision: View {
    let nombre: String
    var tamano: CGFloat = 40

    static let paletas: [PaletaParche] = [
        PaletaParche(hilo: Color(hex: 0xF2EAD3), banda: Color(hex: 0x1F3A68), campoClaro: Color(hex: 0x16264A),
                     campoOscuro: Color(hex: 0x050A16), planetaClaro: Color(hex: 0x7FC1E8), planetaOscuro: Color(hex: 0x1D4E89)),
        PaletaParche(hilo: Color(hex: 0xFFD166), banda: Color(hex: 0x7A1F2B), campoClaro: Color(hex: 0x2A1838),
                     campoOscuro: Color(hex: 0x07040C), planetaClaro: Color(hex: 0xF4A261), planetaOscuro: Color(hex: 0xB5562A)),
        PaletaParche(hilo: Color(hex: 0xE9F5F2), banda: Color(hex: 0x2D6A4F), campoClaro: Color(hex: 0x123629),
                     campoOscuro: Color(hex: 0x05100C), planetaClaro: Color(hex: 0x95D5B2), planetaOscuro: Color(hex: 0x2D6A4F)),
        PaletaParche(hilo: Color(hex: 0xFFFFFF), banda: Color(hex: 0x3D2C8D), campoClaro: Color(hex: 0x1F1545),
                     campoOscuro: Color(hex: 0x07041A), planetaClaro: Color(hex: 0xC77DFF), planetaOscuro: Color(hex: 0x5A189A)),
        PaletaParche(hilo: Color(hex: 0xFFE8D6), banda: Color(hex: 0xB23A48), campoClaro: Color(hex: 0x262626),
                     campoOscuro: Color(hex: 0x0A0A0A), planetaClaro: Color(hex: 0xFFB4A2), planetaOscuro: Color(hex: 0xC9184A)),
        PaletaParche(hilo: Color(hex: 0xF8F9FA), banda: Color(hex: 0x264653), campoClaro: Color(hex: 0x123039),
                     campoOscuro: Color(hex: 0x040B0E), planetaClaro: Color(hex: 0xE9C46A), planetaOscuro: Color(hex: 0xE76F51))
    ]

    static func paleta(_ nombre: String) -> PaletaParche {
        var hash: UInt64 = 1469598103934665603
        for byte in nombre.utf8 {
            hash = (hash ^ UInt64(byte)) &* 1099511628211
        }
        return paletas[Int(hash % UInt64(paletas.count))]
    }

    var body: some View {
        let paleta = ParcheMision.paleta(nombre)
        // Cada círculo va en su propio marco (con padding), sin `inset(by:)`: en macOS 26, un círculo
        // recortado con `inset(by:)` y relleno de degradado se dibujaba como un cuadro negro corrido.
        ZStack {
            Circle()
                .fill(paleta.hilo)
            // Puntada de sobrehilado alrededor del borde.
            Circle()
                .strokeBorder(Color.black.opacity(0.35),
                              style: StrokeStyle(lineWidth: tamano * 0.03, dash: [max(0.8, tamano * 0.012), max(1.2, tamano * 0.022)]))
                .padding(tamano * 0.012)
            Circle()
                .fill(paleta.banda)
                .padding(tamano * 0.045)
            // El brillo del campo queda donde estaba: (0.4, 0.35) del parche entero.
            Circle()
                .fill(RadialGradient(colors: [paleta.campoClaro, paleta.campoOscuro],
                                     center: UnitPoint(x: 1.0 / 3.0, y: 0.25), startRadius: 0, endRadius: tamano * 0.4))
                .padding(tamano * 0.2)
            Circle()
                .strokeBorder(paleta.hilo.opacity(0.8), lineWidth: max(0.8, tamano * 0.015))
                .padding(tamano * 0.2)
            Emblema(paleta: paleta)
                .frame(width: tamano * 0.56, height: tamano * 0.56)
            if tamano >= 56 {
                TextoCurvo(texto: nombre, radio: tamano * 0.385, tamano: tamano * 0.105, color: paleta.hilo)
            }
            TexturaGrano(opacidad: 0.22)
                .clipShape(Circle())
        }
        .frame(width: tamano, height: tamano)
        .shadow(color: Color.black.opacity(0.45), radius: tamano * 0.05, x: 0, y: tamano * 0.03)
        .accessibilityHidden(true)
    }
}

/// Planeta con su órbita: la mitad trasera de la órbita pasa detrás del planeta y la delantera por enfrente.
struct Emblema: View {
    let paleta: PaletaParche

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            let centro = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let grosor = max(1, s * 0.035)
            ZStack {
                Ellipse()
                    .trim(from: 0.5, to: 1)
                    .stroke(paleta.hilo.opacity(0.85), style: StrokeStyle(lineWidth: grosor, lineCap: .round))
                    .frame(width: s * 0.95, height: s * 0.34)
                    .rotationEffect(.degrees(-18))
                    .position(centro)
                Circle()
                    .fill(RadialGradient(colors: [paleta.planetaClaro, paleta.planetaOscuro],
                                         center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: s * 0.3))
                    .frame(width: s * 0.5, height: s * 0.5)
                    .position(centro)
                Ellipse()
                    .trim(from: 0, to: 0.5)
                    .stroke(paleta.hilo, style: StrokeStyle(lineWidth: grosor, lineCap: .round))
                    .frame(width: s * 0.95, height: s * 0.34)
                    .rotationEffect(.degrees(-18))
                    .position(centro)
                ForEach(0..<3, id: \.self) { i in
                    let estrellas: [CGPoint] = [CGPoint(x: 0.12, y: 0.16), CGPoint(x: 0.86, y: 0.2), CGPoint(x: 0.8, y: 0.86)]
                    Circle()
                        .fill(paleta.hilo)
                        .frame(width: s * 0.06, height: s * 0.06)
                        .position(x: estrellas[i].x * geo.size.width, y: estrellas[i].y * geo.size.height)
                }
            }
        }
    }
}

/// Texto bordado sobre la banda superior del parche.
struct TextoCurvo: View {
    let texto: String
    let radio: CGFloat
    let tamano: CGFloat
    let color: Color

    var body: some View {
        let letras = Array(texto.uppercased().prefix(18))
        let total = min(210.0, Double(letras.count) * 14.0)
        let paso = letras.count > 1 ? total / Double(letras.count - 1) : 0
        ZStack {
            ForEach(Array(letras.enumerated()), id: \.offset) { indice, letra in
                Text(String(letra))
                    .font(.custom("Futura-CondensedExtraBold", size: tamano))
                    .foregroundStyle(color)
                    .offset(y: -radio)
                    .rotationEffect(.degrees(-total / 2 + Double(indice) * paso))
            }
        }
    }
}

import SwiftUI

extension Color {
    init(hex: UInt32, opacidad: Double = 1) {
        let rojo = Double((hex >> 16) & 0xFF) / 255
        let verde = Double((hex >> 8) & 0xFF) / 255
        let azul = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: rojo, green: verde, blue: azul, opacity: opacidad)
    }
}

enum TemaID: String, CaseIterable, Identifiable {
    case sala, nebulosa, codigo, steampunk, sakura, kintsugi, vaporwave

    var id: String { rawValue }
}

/// Paleta, letras y material de cada tema. Solo cambia la apariencia.
struct Tema {
    let id: TemaID
    let nombreES: String
    let nombreEN: String
    let fondo: Color
    let panel: Color
    let texto: Color
    let textoSuave: Color
    let grabado: Color
    let acento: Color
    let textoSobreAcento: Color
    let peligro: Color
    let exito: Color
    let lectura: Color
    let fuenteTitulo: String
    let fuenteRotulo: String
    let metal: Bool
    let oscuro: Bool

    func nombre(_ idioma: Idioma) -> String {
        idioma == .es ? nombreES : nombreEN
    }

    func titulo(_ tamano: CGFloat) -> Font { .custom(fuenteTitulo, size: tamano) }
    func rotulo(_ tamano: CGFloat) -> Font { .custom(fuenteRotulo, size: tamano) }

    static func de(_ id: TemaID) -> Tema {
        switch id {
        case .sala: return sala
        case .nebulosa: return nebulosa
        case .codigo: return codigo
        case .steampunk: return steampunk
        case .sakura: return sakura
        case .kintsugi: return kintsugi
        case .vaporwave: return vaporwave
        }
    }

    /// Sala de control de 1969: consolas gris verdoso, baquelita, fósforo y luz ámbar.
    /// Futura es la letra de la placa que el Apollo 11 dejó en la Luna.
    static let sala = Tema(
        id: .sala, nombreES: "Sala de control 1969", nombreEN: "Control Room 1969",
        fondo: Color(hex: 0x0C1214), panel: Color(hex: 0x3B4844),
        texto: Color(hex: 0xEAE6D8), textoSuave: Color(hex: 0xA9B3AD), grabado: Color(hex: 0xEAE6D8),
        acento: Color(hex: 0xFFB23E), textoSobreAcento: Color(hex: 0x1D1406),
        peligro: Color(hex: 0xE5483B), exito: Color(hex: 0x7DF2A6), lectura: Color(hex: 0x7DF2A6),
        fuenteTitulo: "Futura-CondensedExtraBold", fuenteRotulo: "Futura-Medium",
        metal: true, oscuro: true)

    static let nebulosa = Tema(
        id: .nebulosa, nombreES: "Nebulosa Andromeda", nombreEN: "Andromeda Nebula",
        fondo: Color(hex: 0x0B0B1E), panel: Color(hex: 0x1C1745),
        texto: Color(hex: 0xF1EEFF), textoSuave: Color(hex: 0xB8B0DD), grabado: Color(hex: 0xD9D1FF),
        acento: Color(hex: 0x22D3EE), textoSobreAcento: Color(hex: 0x04161C),
        peligro: Color(hex: 0xFF5C7A), exito: Color(hex: 0x7CF0C8), lectura: Color(hex: 0x22D3EE),
        fuenteTitulo: "Didot-Bold", fuenteRotulo: "AvenirNextCondensed-DemiBold",
        metal: false, oscuro: true)

    static let codigo = Tema(
        id: .codigo, nombreES: "Lluvia de código", nombreEN: "Code Rain",
        fondo: Color(hex: 0x020A04), panel: Color(hex: 0x072312),
        texto: Color(hex: 0xC9FFD8), textoSuave: Color(hex: 0x74D493), grabado: Color(hex: 0x9CFFB9),
        acento: Color(hex: 0x3DFF7E), textoSobreAcento: Color(hex: 0x021208),
        peligro: Color(hex: 0xFF5050), exito: Color(hex: 0x3DFF7E), lectura: Color(hex: 0x3DFF7E),
        fuenteTitulo: "Menlo-Bold", fuenteRotulo: "Menlo-Regular",
        metal: false, oscuro: true)

    static let steampunk = Tema(
        id: .steampunk, nombreES: "Steampunk", nombreEN: "Steampunk",
        fondo: Color(hex: 0x1C130B), panel: Color(hex: 0x4A3321),
        texto: Color(hex: 0xF7E8C9), textoSuave: Color(hex: 0xD1B88E), grabado: Color(hex: 0xF3D69C),
        acento: Color(hex: 0xE2A43B), textoSobreAcento: Color(hex: 0x1F1206),
        peligro: Color(hex: 0xD4472C), exito: Color(hex: 0x9DD47C), lectura: Color(hex: 0xF3C66E),
        fuenteTitulo: "Copperplate-Bold", fuenteRotulo: "Copperplate",
        metal: true, oscuro: true)

    static let sakura = Tema(
        id: .sakura, nombreES: "Sakura", nombreEN: "Sakura",
        fondo: Color(hex: 0xFDEFF3), panel: Color(hex: 0xFFFFFF),
        texto: Color(hex: 0x3A2331), textoSuave: Color(hex: 0x86607A), grabado: Color(hex: 0x6E3A58),
        acento: Color(hex: 0xC92F66), textoSobreAcento: Color(hex: 0xFFFFFF),
        peligro: Color(hex: 0xC8323C), exito: Color(hex: 0x2F9E6E), lectura: Color(hex: 0xF7A8C6),
        fuenteTitulo: "HiraMinProN-W6", fuenteRotulo: "HiraMinProN-W3",
        metal: false, oscuro: false)

    static let kintsugi = Tema(
        id: .kintsugi, nombreES: "Kintsugi", nombreEN: "Kintsugi",
        fondo: Color(hex: 0x111111), panel: Color(hex: 0x1D1D1D),
        texto: Color(hex: 0xF3EFE6), textoSuave: Color(hex: 0xB8B1A2), grabado: Color(hex: 0xE7C66E),
        acento: Color(hex: 0xD8AD4E), textoSobreAcento: Color(hex: 0x1A1305),
        peligro: Color(hex: 0xCC4A3C), exito: Color(hex: 0x8CCBA1), lectura: Color(hex: 0xE7C66E),
        fuenteTitulo: "HiraMinProN-W6", fuenteRotulo: "HiraMinProN-W3",
        metal: false, oscuro: true)

    static let vaporwave = Tema(
        id: .vaporwave, nombreES: "Vaporwave", nombreEN: "Vaporwave",
        fondo: Color(hex: 0x1A0B2E), panel: Color(hex: 0x2C1552),
        texto: Color(hex: 0xFFF2FF), textoSuave: Color(hex: 0xD9BBF5), grabado: Color(hex: 0xFFBDF2),
        acento: Color(hex: 0xFF71CE), textoSobreAcento: Color(hex: 0x22062F),
        peligro: Color(hex: 0xFF4F6D), exito: Color(hex: 0x05FFA1), lectura: Color(hex: 0x01CDFE),
        fuenteTitulo: "AvenirNextCondensed-Heavy", fuenteRotulo: "AvenirNextCondensed-DemiBold",
        metal: false, oscuro: true)
}

import SwiftUI

enum Idioma: String, CaseIterable, Identifiable {
    case es, en

    var id: String { rawValue }
    var etiqueta: String { self == .es ? "ES" : "EN" }
}

/// Preferencias de la cabina: idioma, tema, transparencia, fondo animado y sonidos.
final class Ajustes: ObservableObject {
    static let compartidos = Ajustes()

    @Published var idioma: Idioma {
        didSet { UserDefaults.standard.set(idioma.rawValue, forKey: "idioma") }
    }
    @Published var temaID: TemaID {
        didSet { UserDefaults.standard.set(temaID.rawValue, forKey: "tema") }
    }
    /// 1 = paneles opacos; valores menores dejan ver el fondo.
    @Published var opacidadPaneles: Double {
        didSet { UserDefaults.standard.set(opacidadPaneles, forKey: "opacidadPaneles") }
    }
    @Published var fondoAnimado: Bool {
        didSet { UserDefaults.standard.set(fondoAnimado, forKey: "fondoAnimado") }
    }
    @Published var sonidos: Bool {
        didSet { UserDefaults.standard.set(sonidos, forKey: "sonidos") }
    }
    /// Buscar, descargar e instalar versiones nuevas sin reinstalar a mano.
    @Published var actualizarSola: Bool {
        didSet { UserDefaults.standard.set(actualizarSola, forKey: "actualizarSola") }
    }

    private init() {
        let d = UserDefaults.standard
        let idiomaDelSistema: Idioma = (Locale.preferredLanguages.first ?? "es").hasPrefix("es") ? .es : .en
        _idioma = Published(initialValue: Idioma(rawValue: d.string(forKey: "idioma") ?? "") ?? idiomaDelSistema)
        _temaID = Published(initialValue: TemaID(rawValue: d.string(forKey: "tema") ?? "") ?? .sala)
        _opacidadPaneles = Published(initialValue: (d.object(forKey: "opacidadPaneles") as? Double) ?? 0.80)
        _fondoAnimado = Published(initialValue: (d.object(forKey: "fondoAnimado") as? Bool) ?? true)
        _sonidos = Published(initialValue: (d.object(forKey: "sonidos") as? Bool) ?? true)
        _actualizarSola = Published(initialValue: (d.object(forKey: "actualizarSola") as? Bool) ?? true)
    }

    var tema: Tema { Tema.de(temaID) }

    /// Texto en el idioma elegido.
    func t(_ es: String, _ en: String) -> String {
        idioma == .es ? es : en
    }
}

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
        didSet {
            UserDefaults.standard.set(temaID.rawValue, forKey: "tema")
            // Un tema recién elegido queda a prueba unos segundos: si cierra la app, la siguiente vez abre segura.
            Ajustes.ponerAPrueba()
        }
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
    /// La app se cerró sola durante el arranque anterior: esta vez abre con el tema de fábrica y sin dibujo de fondo.
    @Published var arranqueSeguro: Bool

    private static let claveArranque = "arranqueEnCurso"

    private init() {
        let d = UserDefaults.standard
        // Arranque seguro: la marca se pone al abrir y se quita cuando la app lleva unos segundos sana o se cierra
        // con normalidad. Si sigue puesta, el arranque anterior terminó en un cierre inesperado (por ejemplo, por un
        // tema que falla al dibujarse), así que esta vez se vuelve al tema de fábrica para que la app pueda abrir.
        var seguro = false
        if !ModoPrueba.activo {
            if d.bool(forKey: Ajustes.claveArranque) {
                seguro = true
                d.set(TemaID.sala.rawValue, forKey: "tema")
            }
            d.set(true, forKey: Ajustes.claveArranque)
            _ = d.synchronize()
        }
        let idiomaDelSistema: Idioma = (Locale.preferredLanguages.first ?? "es").hasPrefix("es") ? .es : .en
        _idioma = Published(initialValue: Idioma(rawValue: d.string(forKey: "idioma") ?? "") ?? idiomaDelSistema)
        _temaID = Published(initialValue: TemaID(rawValue: d.string(forKey: "tema") ?? "") ?? .sala)
        _opacidadPaneles = Published(initialValue: (d.object(forKey: "opacidadPaneles") as? Double) ?? 0.80)
        _fondoAnimado = Published(initialValue: (d.object(forKey: "fondoAnimado") as? Bool) ?? true)
        _sonidos = Published(initialValue: (d.object(forKey: "sonidos") as? Bool) ?? true)
        _actualizarSola = Published(initialValue: (d.object(forKey: "actualizarSola") as? Bool) ?? true)
        _arranqueSeguro = Published(initialValue: seguro)
    }

    /// Deja la marca de «a prueba» y la quita si la app sigue en pie a los 8 segundos.
    static func ponerAPrueba() {
        guard !ModoPrueba.activo else { return }
        UserDefaults.standard.set(true, forKey: claveArranque)
        _ = UserDefaults.standard.synchronize()
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
            arranqueSano()
        }
    }

    /// La app ya arrancó bien (o se cierra con normalidad): la próxima vez abre como siempre.
    static func arranqueSano() {
        guard !ModoPrueba.activo else { return }
        UserDefaults.standard.set(false, forKey: claveArranque)
    }

    var tema: Tema { Tema.de(temaID) }

    /// Texto en el idioma elegido.
    func t(_ es: String, _ en: String) -> String {
        idioma == .es ? es : en
    }
}
